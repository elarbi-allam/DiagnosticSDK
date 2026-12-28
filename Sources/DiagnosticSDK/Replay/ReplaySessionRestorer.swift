import Foundation
import UIKit

#if canImport(DiagnosticSDKObjC)
import DiagnosticSDKObjC
#endif

struct EncryptedReplayTrace: Sendable {
    let wrapper: SecureTraceWrapper
    let traceFileID: String
}

struct ReplayTraceFile: Sendable {
    let url: URL
    let traceFileID: String
}

enum ReplayTraceRestoration {
    case restorable(trace: SessionTrace, traceFileID: String)
    case loadableOnStart(ReplayTraceFile)
    case traceFileDeleted
    case passwordRequired(EncryptedReplayTrace)
    case passwordRejected(EncryptedReplayTrace)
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
    private let inspectTraceContent: @Sendable (URL) throws -> TraceSessionFileLoader.InspectedTraceContent
    private let decodePlainTrace: @Sendable (URL) throws -> SessionTrace
    private let decryptTrace: @Sendable (SecureTraceWrapper, String) throws -> SessionTrace

    init(
        fileService: SessionHistoryFileServicing = LiveSessionHistoryFileService(),
        inspectTraceContent: @escaping @Sendable (URL) throws -> TraceSessionFileLoader.InspectedTraceContent = { try TraceSessionFileLoader.inspectTraceContent(from: $0) },
        decodePlainTrace: @escaping @Sendable (URL) throws -> SessionTrace = { try TraceSessionFileLoader.decodePlainTrace(from: $0) },
        decryptTrace: @escaping @Sendable (SecureTraceWrapper, String) throws -> SessionTrace = { try TraceSessionFileLoader.decryptSession(wrapper: $0, password: $1) }
    ) {
        self.fileService = fileService
        self.inspectTraceContent = inspectTraceContent
        self.decodePlainTrace = decodePlainTrace
        self.decryptTrace = decryptTrace
    }

    func restoration(ofTraceNamed traceName: String) -> ReplayTraceRestoration {
        guard let traceFiles = try? fileService.listTraceFiles() else { return .temporarilyUnreadable }
        guard let traceFile = traceFiles.first(where: { Self.traceFile($0, isNamed: traceName) }) else { return .traceFileDeleted }
        do {
            switch try inspectTraceContent(traceFile.url) {
            case .plain:
                return .loadableOnStart(ReplayTraceFile(url: traceFile.url, traceFileID: traceFile.id))
            case .encrypted(let wrapper):
                return .passwordRequired(EncryptedReplayTrace(wrapper: wrapper, traceFileID: traceFile.id))
            }
        } catch TraceSessionFileLoaderError.fileReadFailed {
            return .temporarilyUnreadable
        } catch {
            return .unreadable
        }
    }

    func restoration(of traceFile: ReplayTraceFile) -> ReplayTraceRestoration {
        do {
            return .restorable(trace: try decodePlainTrace(traceFile.url), traceFileID: traceFile.traceFileID)
        } catch TraceSessionFileLoaderError.fileReadFailed {
            return .temporarilyUnreadable
        } catch {
            return .unreadable
        }
    }

    func restoration(of encryptedTrace: EncryptedReplayTrace, password: String) -> ReplayTraceRestoration {
        let trimmedPassword = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPassword.isEmpty else { return .passwordRequired(encryptedTrace) }
        do {
            return .restorable(trace: try decryptTrace(encryptedTrace.wrapper, trimmedPassword), traceFileID: encryptedTrace.traceFileID)
        } catch TraceSessionFileLoaderError.wrongPasswordOrCorruptedFile {
            return .passwordRejected(encryptedTrace)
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
    private static let backgroundLaunchHoldNanoseconds: UInt64 = 3_000_000_000

    private let replayManager: ReplayManager
    private let restorationPolicy: ReplayRestorationPolicy
    private let restorationResolver: ReplayTraceRestorationResolver
    private let taskResumeGate = ReplayTaskResumeGate()
    private var applicationObservers: [NSObjectProtocol] = []
    private var launchPrompt: ReplayLaunchPromptViewModel?
    private var encryptedTrace: EncryptedReplayTrace?
    private var candidatePreparation: Task<Void, Never>?
    private var isStartingWithReplay = false
    private var backgroundLaunchRelease: Task<Void, Never>?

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
        holdTasksUntilActivation()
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

    private func holdTasksUntilActivation() {
        guard !replayManager.isReplayActive, restorationPolicy.pendingRestoration() != nil else { return }
        startHoldingTasks()
        backgroundLaunchRelease = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: Self.backgroundLaunchHoldNanoseconds)
            guard !Task.isCancelled, UIApplication.shared.applicationState == .background else { return }
            self?.releaseHeldTasks()
        }
    }

    private func startHoldingTasks() {
        taskResumeGate.startHolding()
        DiagnosticSDKNetworkHooks.taskResumeGate = taskResumeGate
    }

    private func restorePendingReplay() {
        backgroundLaunchRelease?.cancel()
        backgroundLaunchRelease = nil
        guard launchPrompt == nil else { return }
        guard !replayManager.isReplayActive, let pendingRestoration = restorationPolicy.pendingRestoration() else {
            releaseHeldTasks()
            return
        }

        startHoldingTasks()

        let launchPrompt = ReplayLaunchPromptViewModel(
            traceTitle: URL(fileURLWithPath: pendingRestoration.traceName).deletingPathExtension().lastPathComponent,
            heldTaskCountPublisher: taskResumeGate.heldTaskCountPublisher,
            onUnlock: { [weak self] password in self?.unlockTrace(of: pendingRestoration, password: password) },
            onStartWithReplay: { [weak self] in self?.finishLaunch(of: pendingRestoration, replaying: true) },
            onStartWithoutReplay: { [weak self] in self?.finishLaunch(of: pendingRestoration, replaying: false) }
        )
        self.launchPrompt = launchPrompt
        if !pendingRestoration.isRequestedByLaunchArgument {
            ReplayLaunchPromptCoordinator.shared.present(launchPrompt)
        }
        resolveRestoration(of: pendingRestoration) { $0.restoration(ofTraceNamed: pendingRestoration.traceName) }
    }

    private func unlockTrace(of pendingRestoration: PendingReplayRestoration, password: String) {
        guard let encryptedTrace else { return }
        resolveRestoration(of: pendingRestoration) { $0.restoration(of: encryptedTrace, password: password) }
    }

    private func resolveRestoration(
        of pendingRestoration: PendingReplayRestoration,
        using resolve: @escaping @Sendable (ReplayTraceRestorationResolver) -> ReplayTraceRestoration
    ) {
        launchPrompt?.showLoading()
        let restorationResolver = restorationResolver
        Task.detached(priority: .userInitiated) {
            let restoration = resolve(restorationResolver)
            await MainActor.run {
                ReplaySessionRestorer.shared.apply(restoration, of: pendingRestoration)
            }
        }
    }

    private func apply(_ restoration: ReplayTraceRestoration, of pendingRestoration: PendingReplayRestoration) {
        guard let launchPrompt else { return }
        let traceFileName = pendingRestoration.traceName

        switch restoration {
        case .restorable(let trace, let traceFileID):
            encryptedTrace = nil
            candidatePreparation = ReplayMatchEngine.shared.prepareCandidatesInBackground(for: trace)
            launchPrompt.showReady(.decoded(trace: trace, traceFileID: traceFileID))
        case .loadableOnStart(let traceFile):
            encryptedTrace = nil
            launchPrompt.showReady(.loadableOnStart(traceFile))
        case .passwordRequired(let encryptedTrace):
            self.encryptedTrace = encryptedTrace
            launchPrompt.showPasswordRequired(afterRejection: false)
        case .passwordRejected(let encryptedTrace):
            self.encryptedTrace = encryptedTrace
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

        let continuesStartingWithReplay = isStartingWithReplay && launchPrompt.readyTrace != nil
        isStartingWithReplay = false
        if continuesStartingWithReplay {
            finishLaunch(of: pendingRestoration, replaying: true)
            return
        }
        guard pendingRestoration.isRequestedByLaunchArgument else { return }
        if case .passwordRequired = restoration {
            replayManager.reportRestorationFailure(.passwordRequired(traceFileName: traceFileName))
        }
        finishLaunch(of: pendingRestoration, replaying: launchPrompt.readyTrace != nil)
    }

    private func finishLaunch(of pendingRestoration: PendingReplayRestoration, replaying: Bool) {
        guard let launchPrompt else { return }
        if replaying, case .loadableOnStart(let traceFile) = launchPrompt.readyTrace {
            isStartingWithReplay = true
            resolveRestoration(of: pendingRestoration) { $0.restoration(of: traceFile) }
            return
        }
        isStartingWithReplay = false
        if replaying, case .decoded(let trace, let traceFileID) = launchPrompt.readyTrace {
            do {
                try replayManager.activate(with: trace, traceFileId: traceFileID)
            } catch {
                replayManager.deactivate()
            }
        } else {
            replayManager.deactivate()
        }
        self.launchPrompt = nil
        encryptedTrace = nil
        ReplayLaunchPromptCoordinator.shared.dismiss()
        let candidatePreparation = candidatePreparation
        self.candidatePreparation = nil
        guard replayManager.isReplayActive, let candidatePreparation else {
            releaseHeldTasks()
            return
        }
        Task { @MainActor [weak self] in
            await candidatePreparation.value
            self?.releaseHeldTasks()
        }
    }

    private func releaseHeldTasks() {
        DiagnosticSDKNetworkHooks.taskResumeGate = nil
        taskResumeGate.releaseHeldTasks()
    }
}
