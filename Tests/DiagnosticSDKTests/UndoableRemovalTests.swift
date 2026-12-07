import XCTest
@testable import DiagnosticSDK

@MainActor
final class UndoableRemovalTests: XCTestCase {

    func testClearedLiveSessionIsHiddenUntilUndone() {
        let store = DiagnosticSessionStore()
        store.save(event: Self.event(captureId: "first"))
        let viewModel = LiveSessionViewModel(store: store)
        let loadedSnapshot = expectation(for: NSPredicate { _, _ in !viewModel.snapshot.screens.isEmpty }, evaluatedWith: nil)
        wait(for: [loadedSnapshot], timeout: 2)

        viewModel.clearCurrentSession()

        XCTAssertTrue(viewModel.snapshot.screens.isEmpty)
        XCTAssertTrue(viewModel.isClearUndoAvailable)
        XCTAssertNotNil(store.getInteraction(byId: "first"))

        viewModel.undoClear()

        XCTAssertEqual(viewModel.snapshot.screens.flatMap(\.interactions).map(\.id), ["first"])
        XCTAssertFalse(viewModel.isClearUndoAvailable)
    }

    func testCommittedClearRemovesTheClearedInteractionsFromTheStore() {
        let store = DiagnosticSessionStore()
        store.save(event: Self.event(captureId: "first"))
        let viewModel = LiveSessionViewModel(store: store)

        viewModel.clearCurrentSession()
        viewModel.commitPendingClear()

        XCTAssertNil(store.getInteraction(byId: "first"))
        XCTAssertFalse(viewModel.isClearUndoAvailable)
    }

    func testUndoneHistoryDeletionKeepsTheFile() {
        let fileManager = RecordingHistoryFileManager()
        let viewModel = SessionHistoryViewModel(fileManager: fileManager, replayCoordinator: InertReplayCoordinator())

        viewModel.delete(file: Self.traceFile)
        XCTAssertEqual(viewModel.pendingDeletionFile, Self.traceFile)

        viewModel.undoDeletion()

        XCTAssertNil(viewModel.pendingDeletionFile)
        XCTAssertTrue(fileManager.deletedFileURLs.value.isEmpty)
    }

    func testCommittedHistoryDeletionDeletesTheFile() {
        let fileManager = RecordingHistoryFileManager()
        let viewModel = SessionHistoryViewModel(fileManager: fileManager, replayCoordinator: InertReplayCoordinator())
        let deletion = expectation(description: "Trace file deleted")
        fileManager.onDelete = { deletion.fulfill() }

        viewModel.delete(file: Self.traceFile)
        viewModel.commitPendingDeletion()

        wait(for: [deletion], timeout: 2)
        XCTAssertEqual(fileManager.deletedFileURLs.value, [Self.traceFile.url])
        XCTAssertNil(viewModel.pendingDeletionFile)
    }

    private static let traceFile = DiagnosticTraceFileInfo(
        id: "/tmp/Dx_ABC.json",
        url: URL(fileURLWithPath: "/tmp/Dx_ABC.json"),
        fileName: "Dx_ABC.json",
        recordingDate: Date(timeIntervalSince1970: 0),
        byteCount: 0,
        source: .session
    )

    private static func event(captureId: String) -> NetworkEvent {
        NetworkEvent(
            request: RequestModel(url: "https://example.com/\(captureId)", method: "GET", headers: [:], body: nil),
            response: ResponseModel(statusCode: 200, headers: [:], bodyBase64: nil, bodySizeBytes: 0, errorDescription: nil, bodyEncoding: nil),
            timestamp: Date(timeIntervalSinceNow: -60),
            captureId: captureId
        )
    }
}

private final class RecordingHistoryFileManager: SessionHistoryFileManaging, @unchecked Sendable {
    let deletedFileURLs = LockedValue<[URL]>([])
    var onDelete: (() -> Void)?

    func listTraceFiles() throws -> [DiagnosticTraceFileInfo] {
        []
    }

    func deleteTraceFile(at fileURL: URL) throws -> SessionHistoryFileService.DeletionReport {
        deletedFileURLs.update(deletedFileURLs.value + [fileURL])
        onDelete?()
        return SessionHistoryFileService.DeletionReport(deleted: true, deletedPath: fileURL.path, debugMessage: "")
    }

    func inspectImportedTrace(at sourceURL: URL) throws -> TraceImportCandidate {
        throw CocoaError(.featureUnsupported)
    }

    func copyImportedTrace(from sourceURL: URL) throws -> URL {
        throw CocoaError(.featureUnsupported)
    }

    func createSafeExportTemporaryFile(from traceFileURL: URL, password: String) throws -> URL {
        throw CocoaError(.featureUnsupported)
    }

    func createReadableReportTemporaryFile(from traceFileURL: URL, format: SessionReportFormat) throws -> URL {
        throw CocoaError(.featureUnsupported)
    }

    func createShareableTraceFile(from traceFileURL: URL) throws -> URL {
        throw CocoaError(.featureUnsupported)
    }
}

private struct InertReplayCoordinator: SessionReplayCoordinating {
    func activateReplay(for file: DiagnosticTraceFileInfo, password: String?) async throws {}
    func stopReplay() {}
    func isReplaySelected(_ file: DiagnosticTraceFileInfo) -> Bool { false }
    func releaseReplay(of deletedFiles: [DiagnosticTraceFileInfo]) {}
}
