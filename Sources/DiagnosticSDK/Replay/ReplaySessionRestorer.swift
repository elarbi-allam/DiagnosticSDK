import Foundation

@MainActor
struct ReplaySessionRestorer {
    private let replayManager: ReplayManager
    private let persistenceStore: ReplayPersistenceStore

    init(replayManager: ReplayManager = .shared, persistenceStore: ReplayPersistenceStore = ReplayPersistenceStore()) {
        self.replayManager = replayManager
        self.persistenceStore = persistenceStore
    }

    func restorePersistedReplayIfNeeded() {
        guard !replayManager.isReplayActive, let traceFileName = persistenceStore.activeTraceFileName else { return }

        guard
            let traceFile = try? SessionHistoryFileService.listTraceFiles().first(where: { $0.fileName == traceFileName }),
            let trace = try? TraceSessionFileLoader.loadTrace(from: traceFile.url, password: nil),
            (try? replayManager.activate(with: trace, traceFileId: traceFile.id)) != nil
        else {
            persistenceStore.activeTraceFileName = nil
            return
        }
    }
}
