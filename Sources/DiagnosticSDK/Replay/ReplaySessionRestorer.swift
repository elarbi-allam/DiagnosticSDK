import Foundation

enum ReplayTraceRestoration {
    case restorable(trace: SessionTrace, traceFileID: String)
    case traceFileDeleted
    case passwordRequired
    case temporarilyUnreadable
}

enum ReplayRestorationFailure: Equatable {
    case traceFileDeleted(traceFileName: String)
    case passwordRequired(traceFileName: String)

    var traceFileName: String {
        switch self {
        case .traceFileDeleted(let traceFileName), .passwordRequired(let traceFileName):
            return traceFileName
        }
    }
}

struct ReplayTraceRestorationResolver: Sendable {
    private let fileService: SessionHistoryFileServicing
    private let loadTrace: @Sendable (URL) throws -> SessionTrace

    init(
        fileService: SessionHistoryFileServicing = LiveSessionHistoryFileService(),
        loadTrace: @escaping @Sendable (URL) throws -> SessionTrace = { try TraceSessionFileLoader.loadTrace(from: $0, password: nil) }
    ) {
        self.fileService = fileService
        self.loadTrace = loadTrace
    }

    func restoration(ofTraceFileNamed traceFileName: String) -> ReplayTraceRestoration {
        guard let traceFiles = try? fileService.listTraceFiles() else { return .temporarilyUnreadable }
        guard let traceFile = traceFiles.first(where: { $0.fileName == traceFileName }) else { return .traceFileDeleted }
        do {
            return .restorable(trace: try loadTrace(traceFile.url), traceFileID: traceFile.id)
        } catch TraceSessionFileLoaderError.passwordRequired {
            return .passwordRequired
        } catch {
            return .temporarilyUnreadable
        }
    }
}

@MainActor
struct ReplaySessionRestorer {
    private let replayManager: ReplayManager
    private let persistenceStore: ReplayPersistenceStore

    init(
        replayManager: ReplayManager = .shared,
        persistenceStore: ReplayPersistenceStore = ReplayPersistenceStore()
    ) {
        self.replayManager = replayManager
        self.persistenceStore = persistenceStore
    }

    var pendingTraceFileName: String? {
        replayManager.isReplayActive ? nil : persistenceStore.activeTraceFileName
    }

    func apply(_ restoration: ReplayTraceRestoration, ofTraceFileNamed traceFileName: String) {
        guard pendingTraceFileName == traceFileName else { return }

        switch restoration {
        case .restorable(let trace, let traceFileID):
            if (try? replayManager.activate(with: trace, traceFileId: traceFileID)) == nil {
                persistenceStore.activeTraceFileName = nil
            }
        case .traceFileDeleted:
            persistenceStore.activeTraceFileName = nil
            replayManager.reportRestorationFailure(.traceFileDeleted(traceFileName: traceFileName))
        case .passwordRequired:
            persistenceStore.activeTraceFileName = nil
            replayManager.reportRestorationFailure(.passwordRequired(traceFileName: traceFileName))
        case .temporarilyUnreadable:
            break
        }
    }
}
