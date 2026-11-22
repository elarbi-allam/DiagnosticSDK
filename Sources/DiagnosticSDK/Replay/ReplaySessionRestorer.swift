import Foundation

enum ReplayTraceRestoration {
    case restorable(trace: SessionTrace, traceFileID: String)
    case traceFileDeleted
    case temporarilyUnreadable
}

struct ReplayTraceRestorationResolver {
    private let fileService: SessionHistoryFileServicing
    private let loadTrace: (URL) throws -> SessionTrace

    init(
        fileService: SessionHistoryFileServicing = LiveSessionHistoryFileService(),
        loadTrace: @escaping (URL) throws -> SessionTrace = { try TraceSessionFileLoader.loadTrace(from: $0, password: nil) }
    ) {
        self.fileService = fileService
        self.loadTrace = loadTrace
    }

    func restoration(ofTraceFileNamed traceFileName: String) -> ReplayTraceRestoration {
        guard let traceFiles = try? fileService.listTraceFiles() else { return .temporarilyUnreadable }
        guard let traceFile = traceFiles.first(where: { $0.fileName == traceFileName }) else { return .traceFileDeleted }
        guard let trace = try? loadTrace(traceFile.url) else { return .temporarilyUnreadable }
        return .restorable(trace: trace, traceFileID: traceFile.id)
    }
}

@MainActor
struct ReplaySessionRestorer {
    private let replayManager: ReplayManager
    private let persistenceStore: ReplayPersistenceStore
    private let restorationResolver: ReplayTraceRestorationResolver

    init(
        replayManager: ReplayManager = .shared,
        persistenceStore: ReplayPersistenceStore = ReplayPersistenceStore(),
        restorationResolver: ReplayTraceRestorationResolver = ReplayTraceRestorationResolver()
    ) {
        self.replayManager = replayManager
        self.persistenceStore = persistenceStore
        self.restorationResolver = restorationResolver
    }

    func restorePersistedReplayIfNeeded() {
        guard !replayManager.isReplayActive, let traceFileName = persistenceStore.activeTraceFileName else { return }

        switch restorationResolver.restoration(ofTraceFileNamed: traceFileName) {
        case .restorable(let trace, let traceFileID):
            if (try? replayManager.activate(with: trace, traceFileId: traceFileID)) == nil {
                persistenceStore.activeTraceFileName = nil
            }
        case .traceFileDeleted:
            persistenceStore.activeTraceFileName = nil
        case .temporarilyUnreadable:
            break
        }
    }
}
