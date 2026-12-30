import XCTest
@testable import DiagnosticSDK

@MainActor
final class SessionArchiveTests: XCTestCase {

    private static let exportTimeout: TimeInterval = 10

    private var directory: URL!
    private var library: ScreenshotLibrary!
    private var store: DiagnosticSessionStore!
    private var userDefaults: UserDefaults!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        library = ScreenshotLibrary(fileStore: ScreenshotFileStore(rootDirectory: directory, sessionID: "current"))
        userDefaults = UserDefaults(suiteName: directory.lastPathComponent)
        store = DiagnosticSessionStore(
            archiveWriter: SessionArchiveWriter(archivesDirectory: directory.appendingPathComponent("Archives", isDirectory: true))
        )
        for second in 1...2 {
            _ = try await library.add(
                ScreenshotLibraryTests.image,
                capturedAt: Date(timeIntervalSince1970: Double(second)),
                trackedScreenName: nil
            )
        }
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
        userDefaults.removePersistentDomain(forName: directory.lastPathComponent)
        let savedFileName = "\(archiveName).json"
        let documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? FileManager.default.removeItem(at: documentsDirectory.appendingPathComponent(savedFileName))
    }

    func testTheArchiveContainsOnlyTheChosenFormatsAndScreenshots() async throws {
        let viewModel = makeViewModel()
        viewModel.toggle(.sessionFile)
        viewModel.toggle(.textReport)
        viewModel.toggle(library.screenshots[0])

        viewModel.share()
        let archive = try await sharedArchive(of: viewModel)

        XCTAssertTrue(archive.contains("\(archiveName)_Report.html"))
        XCTAssertTrue(archive.contains("\(archiveName)_Report.txt"))
        XCTAssertFalse(archive.contains("\(archiveName).json"))
        XCTAssertTrue(archive.contains(library.screenshots[1].fileURL.lastPathComponent))
        XCTAssertFalse(archive.contains(library.screenshots[0].fileURL.lastPathComponent))
    }

    func testAnEncryptedSessionAsksForAPasswordFirst() async throws {
        let viewModel = makeViewModel(selectedScreenshotIDs: [])
        viewModel.toggle(.sessionFile)
        viewModel.toggle(.htmlReport)
        viewModel.toggle(.encryptedSession)

        viewModel.share()
        XCTAssertTrue(viewModel.isPasswordPromptPresented)
        XCTAssertFalse(viewModel.isExporting)

        viewModel.share(encryptedWith: "maple-orbit-42")
        let archive = try await sharedArchive(of: viewModel)

        XCTAssertTrue(archive.contains("\(archiveName)_S.json"))
        XCTAssertFalse(archive.contains("\(archiveName).json"))
        XCTAssertFalse(archive.contains("Screenshots"))
    }

    func testTheEncryptionNoticeAppearsOnlyWhenSomethingStaysReadable() {
        let viewModel = makeViewModel(selectedScreenshotIDs: [])
        XCTAssertNil(viewModel.encryptionNotice)

        viewModel.toggle(.encryptedSession)
        XCTAssertNotNil(viewModel.encryptionNotice)

        viewModel.toggle(.sessionFile)
        viewModel.toggle(.htmlReport)
        XCTAssertNil(viewModel.encryptionNotice)

        viewModel.toggle(library.screenshots[0])
        XCTAssertNotNil(viewModel.encryptionNotice)
    }

    func testAnEmptyArchiveCannotBeShared() {
        let viewModel = makeViewModel()
        viewModel.toggle(.sessionFile)
        viewModel.toggle(.htmlReport)
        XCTAssertTrue(viewModel.canShare)

        viewModel.toggleEveryScreenshot()

        XCTAssertFalse(viewModel.canShare)
    }

    func testAMissingScreenshotFailsInsteadOfSharingAnIncompleteArchive() async throws {
        let viewModel = makeViewModel()
        try FileManager.default.removeItem(at: library.screenshots[0].fileURL)

        viewModel.share()
        let failure = expectation(for: NSPredicate { _, _ in viewModel.exportErrorMessage != nil }, evaluatedWith: nil)
        await fulfillment(of: [failure], timeout: Self.exportTimeout)

        XCTAssertNil(viewModel.shareItem)
        XCTAssertFalse(viewModel.isExporting)
    }

    func testNotesTravelWithTheScreenshots() async throws {
        library.setNote("The balance is wrong", forScreenshotWithID: library.screenshots[0].id)
        let viewModel = makeViewModel()

        viewModel.share()
        let archive = try await sharedArchive(of: viewModel)

        XCTAssertTrue(archive.contains("Screenshots/Notes.txt"))
        let notes = try XCTUnwrap(ScreenshotNotesFormatter.text(for: library.screenshots))
        XCTAssertTrue(notes.contains("The balance is wrong"))
        XCTAssertTrue(notes.contains(library.screenshots[0].fileURL.lastPathComponent))
        XCTAssertFalse(notes.contains(library.screenshots[1].fileURL.lastPathComponent))
    }

    func testTheChosenFormatsAreRemembered() async throws {
        let viewModel = makeViewModel()
        viewModel.toggle(.htmlReport)
        viewModel.toggle(.textReport)

        viewModel.share()
        _ = try await sharedArchive(of: viewModel)

        XCTAssertEqual(makeViewModel().selectedFormats, [.sessionFile, .textReport])
    }

    func testACancelledExportSharesNothingAndReportsNoError() async throws {
        let viewModel = makeViewModel()

        viewModel.share()
        viewModel.cancelExport()
        XCTAssertFalse(viewModel.isExporting)
        let store = store!
        await withCheckedContinuation { continuation in
            store.exportSessionArchive(SessionArchiveContent(documents: [], screenshots: []), reportingTo: Progress()) { _ in
                continuation.resume()
            }
        }

        XCTAssertNil(viewModel.shareItem)
        XCTAssertNil(viewModel.exportErrorMessage)
    }

    func testACancelledExportStopsAtTheNextStepWithoutLeavingAnArchive() async throws {
        let progress = Progress()
        progress.cancel()
        let store = store!
        let content = SessionArchiveContent(documents: [.sessionFile], screenshots: library.screenshots)

        let archiveURL = await withCheckedContinuation { continuation in
            store.exportSessionArchive(content, reportingTo: progress) { continuation.resume(returning: $0) }
        }

        XCTAssertNil(archiveURL)
        XCTAssertEqual(progress.completedUnitCount, 1)
        let archivesDirectory = directory.appendingPathComponent("Archives", isDirectory: true)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: archivesDirectory.path), [])
    }

    func testEveryAnnouncedStepIsCompleted() async throws {
        let content = SessionArchiveContent(documents: [.sessionFile, .htmlReport], screenshots: library.screenshots)
        let progress = Progress(totalUnitCount: Int64(content.steps.count))
        let store = store!

        let archiveURL = await withCheckedContinuation { continuation in
            store.exportSessionArchive(content, reportingTo: progress) { continuation.resume(returning: $0) }
        }

        XCTAssertNotNil(archiveURL)
        XCTAssertEqual(content.steps[Int(progress.completedUnitCount)], .savingToHistory)
        XCTAssertEqual(
            SessionArchiveExportStatus(steps: content.steps, completedStepCount: 4).message,
            "Adding screenshot 2 of 2…"
        )
    }

    private var archiveName: String {
        "Dx_\(store.currentSessionID.filter(\.isHexDigit).prefix(7).uppercased())"
    }

    private func makeViewModel(selectedScreenshotIDs: Set<CapturedScreenshot.ID>? = nil) -> SessionArchiveViewModel {
        SessionArchiveViewModel(
            request: SessionArchiveRequest(selectedScreenshotIDs: selectedScreenshotIDs),
            library: library,
            store: store,
            userDefaults: userDefaults
        )
    }

    private func sharedArchive(of viewModel: SessionArchiveViewModel) async throws -> String {
        let export = expectation(for: NSPredicate { _, _ in viewModel.shareItem != nil }, evaluatedWith: nil)
        await fulfillment(of: [export], timeout: Self.exportTimeout)
        let archiveURL = try XCTUnwrap(viewModel.shareItem?.url)
        XCTAssertEqual(archiveURL.lastPathComponent, "\(archiveName).zip")
        return String(decoding: try Data(contentsOf: archiveURL), as: UTF8.self)
    }
}
