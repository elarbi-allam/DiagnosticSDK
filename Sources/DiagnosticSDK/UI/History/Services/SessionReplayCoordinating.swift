import Foundation

@MainActor
protocol SessionReplayCoordinating {
    func activateReplay(for file: DiagnosticTraceFileInfo, password: String?) async throws
    func stopReplay()
    func isReplaySelected(_ file: DiagnosticTraceFileInfo) -> Bool
    func releaseReplay(of deletedFiles: [DiagnosticTraceFileInfo])
}

@MainActor
struct SessionReplayCoordinator: SessionReplayCoordinating {
    private let replayManager: ReplayManager

    init(replayManager: ReplayManager = .shared) {
        self.replayManager = replayManager
    }

    func activateReplay(for file: DiagnosticTraceFileInfo, password: String?) async throws {
        let decodedURL = file.url
        let traceFileID = file.id

        try Task.checkCancellation()

        let trace = try await Task.detached(priority: .userInitiated) {
            try TraceSessionFileLoader.loadTrace(from: decodedURL, password: password)
        }.value

        try Task.checkCancellation()

        try replayManager.activate(with: trace, traceFileId: traceFileID, traceFilePassword: password)
    }

    func stopReplay() {
        replayManager.deactivate()
    }

    func isReplaySelected(_ file: DiagnosticTraceFileInfo) -> Bool {
        replayManager.activeReplayTraceFileId == file.id && replayManager.isReplayActive
    }

    func releaseReplay(of deletedFiles: [DiagnosticTraceFileInfo]) {
        let deletedFileIDs = deletedFiles.map(\.id)
        if replayManager.isReplayActive, let activeReplayTraceFileId = replayManager.activeReplayTraceFileId,
           deletedFileIDs.contains(activeReplayTraceFileId) {
            replayManager.deactivate()
        }
        replayManager.forgetReplaySettings(ofTraceFileIDs: deletedFileIDs)
    }
}
