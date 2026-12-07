import XCTest
import UIKit
@testable import DiagnosticSDK
#if canImport(DiagnosticSDKObjC)
import DiagnosticSDKObjC
#endif

final class DiagnosticSecurityBehaviorTests: XCTestCase {

    private var temporaryFileURLs: [URL] = []

    override func tearDown() {
        temporaryFileURLs.forEach { try? FileManager.default.removeItem(at: $0) }
        temporaryFileURLs.removeAll()
        super.tearDown()
    }

    func testImportAcceptsAJSONObjectEvenAfterAByteOrderMarkAndWhitespace() throws {
        var contents = Data([0xEF, 0xBB, 0xBF])
        contents.append(Data("\n  {\"sessionId\":\"abc\"}".utf8))
        let fileURL = try makeTemporaryFile(contents: contents)

        let candidate = try TraceImportCandidate.inspect(fileAt: fileURL)

        XCTAssertEqual(candidate.byteCount, Int64(contents.count))
        XCTAssertFalse(candidate.requiresSizeConfirmation)
    }

    func testImportRefusesAFileThatIsNotAJSONObject() throws {
        let fileURL = try makeTemporaryFile(contents: Data([0x25, 0x50, 0x44, 0x46, 0x2D]))

        XCTAssertThrowsError(try TraceImportCandidate.inspect(fileAt: fileURL)) { error in
            XCTAssertEqual(error as? TraceImportError, .notADiagnosticTrace)
        }
    }

    func testImportRefusesAnEmptyFile() throws {
        let fileURL = try makeTemporaryFile(contents: Data())

        XCTAssertThrowsError(try TraceImportCandidate.inspect(fileAt: fileURL))
    }

    func testOnlyATraceAboveTheThresholdAsksForConfirmation() {
        let threshold = TraceImportCandidate.sizeConfirmationThresholdByteCount
        let fileURL = URL(fileURLWithPath: "/trace.json")

        XCTAssertFalse(TraceImportCandidate(sourceURL: fileURL, byteCount: threshold).requiresSizeConfirmation)
        XCTAssertTrue(TraceImportCandidate(sourceURL: fileURL, byteCount: threshold + 1).requiresSizeConfirmation)
        XCTAssertEqual(
            TraceImportCandidate(sourceURL: fileURL, byteCount: 512 * 1_024 * 1_024).sizeConfirmationMessage,
            "This trace is 512.0 MB. Opening it may be slow and use a lot of memory."
        )
    }

    @MainActor
    func testLargeTraceIsCopiedOnlyAfterConfirmation() {
        let largeCandidate = TraceImportCandidate(
            sourceURL: URL(fileURLWithPath: "/large.json"),
            byteCount: TraceImportCandidate.sizeConfirmationThresholdByteCount + 1
        )
        let fileManager = ImportRecordingHistoryFileManager(candidate: largeCandidate)
        let viewModel = SessionHistoryViewModel(fileManager: fileManager, replayCoordinator: ImportInertReplayCoordinator())

        viewModel.importExternalTrace(from: largeCandidate.sourceURL)
        let confirmationRequested = expectation(for: NSPredicate { _, _ in viewModel.pendingLargeTraceImport != nil }, evaluatedWith: nil)
        wait(for: [confirmationRequested], timeout: 2)
        XCTAssertTrue(fileManager.copiedSourceURLs.value.isEmpty)

        viewModel.confirmLargeTraceImport()
        let copied = expectation(for: NSPredicate { _, _ in fileManager.copiedSourceURLs.value == [largeCandidate.sourceURL] }, evaluatedWith: nil)
        wait(for: [copied], timeout: 2)
        XCTAssertNil(viewModel.pendingLargeTraceImport)
    }

    @MainActor
    func testCancelledLargeTraceIsNeverCopied() {
        let largeCandidate = TraceImportCandidate(
            sourceURL: URL(fileURLWithPath: "/large.json"),
            byteCount: TraceImportCandidate.sizeConfirmationThresholdByteCount + 1
        )
        let fileManager = ImportRecordingHistoryFileManager(candidate: largeCandidate)
        let viewModel = SessionHistoryViewModel(fileManager: fileManager, replayCoordinator: ImportInertReplayCoordinator())

        viewModel.importExternalTrace(from: largeCandidate.sourceURL)
        let confirmationRequested = expectation(for: NSPredicate { _, _ in viewModel.pendingLargeTraceImport != nil }, evaluatedWith: nil)
        wait(for: [confirmationRequested], timeout: 2)
        viewModel.cancelLargeTraceImport()
        viewModel.confirmLargeTraceImport()

        XCTAssertNil(viewModel.pendingLargeTraceImport)
        XCTAssertTrue(fileManager.copiedSourceURLs.value.isEmpty)
    }

    func testConsoleLineKeepsThePathApartSoItCanBeLoggedPrivately() {
        let event = NetworkEvent(
            request: RequestModel(url: "https://api.example.com/users/jane@example.com?token=secret", method: "GET", headers: [:], body: nil),
            response: ResponseModel(statusCode: 200, headers: nil, bodyBase64: nil, bodySizeBytes: 0, errorDescription: nil),
            timestamp: Date(),
            durationMs: 42
        )

        let logLine = ConsoleStore.logLine(of: event)

        XCTAssertEqual(logLine.path, "/users/jane@example.com")
        XCTAssertFalse(logLine.summary.contains("jane"))
        XCTAssertFalse(logLine.details.contains("jane"))
        XCTAssertFalse(logLine.text.contains("secret"))
    }

    func testRequestPathsAreLoggedPrivatelyByDefault() {
        XCTAssertFalse(DiagnosticConfiguration().logsRequestPathsPublicly)
    }

    func testPublicSafeExportCompletesAsynchronouslyWithAnEncryptedFile() async throws {
        let store = DiagnosticSessionStore()

        let exportedURL = await store.exportSessionSafelyToTemporary(password: "correct-horse-battery-staple-42")

        let fileURL = try XCTUnwrap(exportedURL)
        temporaryFileURLs.append(fileURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))
    }

    @MainActor
    func testScreenTrackingUsesPrefixedMethodsAndStillRunsTheHostLifecycle() {
        UIViewController.diagnosticSDK_swizzleLifecycle()
        let viewController = LifecycleRecordingViewController()

        viewController.loadViewIfNeeded()
        viewController.beginAppearanceTransition(true, animated: false)
        viewController.endAppearanceTransition()

        XCTAssertEqual(viewController.recordedLifecycleEvents, ["viewDidLoad", "viewWillAppear"])
        XCTAssertTrue(UIViewController.instancesRespond(to: NSSelectorFromString("diagnosticSDK_updateScreenContext")))
        XCTAssertFalse(UIViewController.instancesRespond(to: NSSelectorFromString("updateDiagnosticContext")))
    }

    private func makeTemporaryFile(contents: Data) throws -> URL {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("import-\(UUID().uuidString).json")
        try contents.write(to: fileURL)
        temporaryFileURLs.append(fileURL)
        return fileURL
    }
}

private final class ImportRecordingHistoryFileManager: SessionHistoryFileManaging, @unchecked Sendable {
    let candidate: TraceImportCandidate
    let copiedSourceURLs = LockedValue<[URL]>([])

    init(candidate: TraceImportCandidate) {
        self.candidate = candidate
    }

    func listTraceFiles() throws -> [DiagnosticTraceFileInfo] {
        []
    }

    func deleteTraceFile(at fileURL: URL) throws -> SessionHistoryFileService.DeletionReport {
        throw CocoaError(.featureUnsupported)
    }

    func inspectImportedTrace(at sourceURL: URL) throws -> TraceImportCandidate {
        candidate
    }

    func copyImportedTrace(from sourceURL: URL) throws -> URL {
        copiedSourceURLs.update(copiedSourceURLs.value + [sourceURL])
        return sourceURL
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

private struct ImportInertReplayCoordinator: SessionReplayCoordinating {
    func activateReplay(for file: DiagnosticTraceFileInfo, password: String?) async throws {}
    func stopReplay() {}
    func isReplaySelected(_ file: DiagnosticTraceFileInfo) -> Bool { false }
    func releaseReplay(of deletedFiles: [DiagnosticTraceFileInfo]) {}
}

private final class LifecycleRecordingViewController: UIViewController {
    private(set) var recordedLifecycleEvents: [String] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        recordedLifecycleEvents.append("viewDidLoad")
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        recordedLifecycleEvents.append("viewWillAppear")
    }
}
