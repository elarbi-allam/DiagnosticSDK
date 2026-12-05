import Foundation
import UIKit

#if canImport(DiagnosticSDKObjC)
import DiagnosticSDKObjC
#endif

enum ReplayTraceRestoration {
    case restorable(trace: SessionTrace, traceFileID: String)
    case traceFileDeleted
    case passwordRequired
    case passwordRejected
    case temporarilyUnreadable
    case unreadable
}

enum ReplayRestorationFailure: Equatable {
    case traceFileDeleted(traceFileName: String)
    case traceFileUnreadable(traceFileName: String)
    case passwordRequired(traceFileName: String)

    var traceFileName: String {
        switch self {
        case .traceFileDeleted(let traceFileName), .traceFileUnreadable(let traceFileName), .passwordRequired(let traceFileName):
            return traceFileName
        }
    }
}

struct ReplayTraceRestorationResolver: Sendable {
    private let fileService: SessionHistoryFileServicing
    private let loadTrace: @Sendable (URL, String?) throws -> SessionTrace

    init(
        fileService: SessionHistoryFileServicing = LiveSessionHistoryFileService(),
        loadTrace: @escaping @Sendable (URL, String?) throws -> SessionTrace = { try TraceSessionFileLoader.loadTrace(from: $0, password: $1) }
    ) {
        self.fileService = fileService
        self.loadTrace = loadTrace
    }

    func restoration(ofTraceNamed traceName: String, password: String? = nil) -> ReplayTraceRestoration {
        guard let traceFiles = try? fileService.listTraceFiles() else { return .temporarilyUnreadable }
        guard let traceFile = traceFiles.first(where: { Self.traceFile($0, isNamed: traceName) }) else { return .traceFileDeleted }
        do {
            return .restorable(trace: try loadTrace(traceFile.url, password), traceFileID: traceFile.id)
        } catch TraceSessionFileLoaderError.passwordRequired {
            return .passwordRequired
        } catch TraceSessionFileLoaderError.wrongPasswordOrCorruptedFile where password != nil {
            return .passwordRejected
        } catch TraceSessionFileLoaderError.fileReadFailed {
            return .temporarilyUnreadable
        } catch {
            return .unreadable
        }
    }

    private static func traceFile(_ traceFile: DiagnosticTraceFileInfo, isNamed traceName: String) -> Bool {
        traceFile.fileName == traceName || URL(fileURLWithPath: traceFile.fileName).deletingPathExtension().lastPathComponent == traceName
    }
}

struct PendingReplayRestoration: Equatable {
    let traceName: String
    let isRequestedByLaunchArgument: Bool
}

struct ReplayRestorationPolicy {
    static let restorationLifetime: TimeInterval = 24 * 60 * 60
    static let launchArgumentKey = "DiagnosticReplayTrace"

    private let persistenceStore: ReplayPersistenceStore
    private let launchArguments: UserDefaults
    private let now: () -> Date

    init(
        persistenceStore: ReplayPersistenceStore = ReplayPersistenceStore(),
        launchArguments: UserDefaults = .standard,
        now: @escaping () -> Date = Date.init
    ) {
        self.persistenceStore = persistenceStore
        self.launchArguments = launchArguments
        self.now = now
    }

    func pendingRestoration() -> PendingReplayRestoration? {
        if let requestedTraceName = launchArguments.string(forKey: Self.launchArgumentKey), !requestedTraceName.isEmpty {
            return PendingReplayRestoration(traceName: requestedTraceName, isRequestedByLaunchArgument: true)
        }
        guard let traceFileName = persistenceStore.activeTraceFileName else { return nil }
        guard let lastReplayUseDate = persistenceStore.lastReplayUseDate,
              now().timeIntervalSince(lastReplayUseDate) <= Self.restorationLifetime else {
            persistenceStore.activeTraceFileName = nil
            return nil
        }
        return PendingReplayRestoration(traceName: traceFileName, isRequestedByLaunchArgument: false)
    }
}

@MainActor
final class ReplaySessionRestorer {
    static let shared = ReplaySessionRestorer()

    private let replayManager: ReplayManager
    private let restorationPolicy: ReplayRestorationPolicy
    private let restorationResolver: ReplayTraceRestorationResolver
    private let taskResumeGate = ReplayTaskResumeGate()
    private var applicationObservers: [NSObjectProtocol] = []
    private var launchPrompt: ReplayLaunchPromptViewModel?

    private init(
        replayManager: ReplayManager = .shared,
        restorationPolicy: ReplayRestorationPolicy = ReplayRestorationPolicy(),
        restorationResolver: ReplayTraceRestorationResolver = ReplayTraceRestorationResolver()
    ) {
        self.replayManager = replayManager
        self.restorationPolicy = restorationPolicy
        self.restorationResolver = restorationResolver
    }

    func start() {
        guard applicationObservers.isEmpty else { return }
        applicationObservers.append(NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                ReplayManager.shared.recordReplayUse()
            }
        })

        guard UIApplication.shared.applicationState == .background else {
            restorePendingReplay()
            return
        }
        var activationObserver: NSObjectProtocol?
        activationObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                activationObserver.map(NotificationCenter.default.removeObserver)
                ReplaySessionRestorer.shared.restorePendingReplay()
            }
        }
    }

    private func restorePendingReplay() {
        guard launchPrompt == nil, !replayManager.isReplayActive,
              let pendingRestoration = restorationPolicy.pendingRestoration() else { return }

        taskResumeGate.startHolding()
        DiagnosticSDKNetworkHooks.taskResumeGate = taskResumeGate

        let launchPrompt = ReplayLaunchPromptViewModel(
            traceTitle: URL(fileURLWithPath: pendingRestoration.traceName).deletingPathExtension().lastPathComponent,
            heldTaskCountPublisher: taskResumeGate.heldTaskCountPublisher,
            onUnlock: { [weak self] password in self?.loadTrace(named: pendingRestoration, password: password) },
            onStartWithReplay: { [weak self] in self?.finishLaunch(replaying: true) },
            onStartWithoutReplay: { [weak self] in self?.finishLaunch(replaying: false) }
        )
        self.launchPrompt = launchPrompt
        if !pendingRestoration.isRequestedByLaunchArgument {
            ReplayLaunchPromptCoordinator.shared.present(launchPrompt)
        }
        loadTrace(named: pendingRestoration, password: nil)
    }

    private func loadTrace(named pendingRestoration: PendingReplayRestoration, password: String?) {
        launchPrompt?.showLoading()
        let restorationResolver = restorationResolver
        Task.detached(priority: .userInitiated) {
            let restoration = restorationResolver.restoration(ofTraceNamed: pendingRestoration.traceName, password: password)
            await MainActor.run {
                ReplaySessionRestorer.shared.apply(restoration, of: pendingRestoration, password: password)
            }
        }
    }

    private func apply(_ restoration: ReplayTraceRestoration, of pendingRestoration: PendingReplayRestoration, password: String?) {
        guard let launchPrompt else { return }
        let traceFileName = pendingRestoration.traceName

        switch restoration {
        case .restorable(let trace, let traceFileID):
            launchPrompt.showReady(trace: trace, traceFileID: traceFileID, password: password)
        case .passwordRequired:
            launchPrompt.showPasswordRequired(afterRejection: false)
        case .passwordRejected:
            launchPrompt.showPasswordRequired(afterRejection: true)
        case .traceFileDeleted:
            replayManager.reportRestorationFailure(.traceFileDeleted(traceFileName: traceFileName))
            launchPrompt.showUnavailable(reason: .traceFileDeleted)
        case .unreadable:
            replayManager.reportRestorationFailure(.traceFileUnreadable(traceFileName: traceFileName))
            launchPrompt.showUnavailable(reason: .traceFileUnreadable)
        case .temporarilyUnreadable:
            launchPrompt.showUnavailable(reason: .traceFileTemporarilyUnreadable)
        }

        guard pendingRestoration.isRequestedByLaunchArgument else { return }
        if case .passwordRequired = restoration {
            replayManager.reportRestorationFailure(.passwordRequired(traceFileName: traceFileName))
        }
        finishLaunch(replaying: launchPrompt.readyTrace != nil)
    }

    private func finishLaunch(replaying: Bool) {
        guard let launchPrompt else { return }
        if replaying, let readyTrace = launchPrompt.readyTrace {
            do {
                try replayManager.activate(
                    with: readyTrace.trace,
                    traceFileId: readyTrace.traceFileID,
                    traceFilePassword: readyTrace.password
                )
            } catch {
                replayManager.deactivate()
            }
        } else {
            replayManager.deactivate()
        }
        self.launchPrompt = nil
        ReplayLaunchPromptCoordinator.shared.dismiss()
        DiagnosticSDKNetworkHooks.taskResumeGate = nil
        taskResumeGate.releaseHeldTasks()
    }
}
