import XCTest
@testable import DiagnosticSDK

@MainActor
final class CapturesViewModelTests: XCTestCase {

    private var directory: URL!
    private var library: ScreenshotLibrary!
    private var userDefaults: UserDefaults!
    private var activation: ScreenshotCaptureActivation!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        library = ScreenshotLibrary(fileStore: ScreenshotFileStore(rootDirectory: directory, sessionID: "current"))
        userDefaults = UserDefaults(suiteName: directory.lastPathComponent)
        activation = makeActivation()
        for day in 1...3 {
            _ = try await library.add(
                ScreenshotLibraryTests.image,
                capturedAt: Date(timeIntervalSince1970: Double(day) * 86_400),
                trackedScreenName: nil
            )
        }
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
        userDefaults.removePersistentDomain(forName: directory.lastPathComponent)
    }

    func testScreenshotsAreGroupedByScreenStartingWithTheLatest() async throws {
        for (second, trackedScreenName) in ["Bank.LoginViewController", "Bank.AccountsView", "Bank.LoginViewController"].enumerated() {
            _ = try await library.add(
                ScreenshotLibraryTests.image,
                capturedAt: Date(timeIntervalSince1970: 1_000_000 + Double(second)),
                trackedScreenName: trackedScreenName
            )
        }

        let viewModel = CapturesViewModel(library: library, activation: activation, userDefaults: userDefaults)

        XCTAssertEqual(viewModel.sections.map(\.title), ["Login", "Accounts", "Screenshot"])
        XCTAssertEqual(viewModel.sections.map(\.screenshots.count), [2, 1, 3])
        XCTAssertGreaterThan(viewModel.visibleScreenshots[0].capturedAt, viewModel.visibleScreenshots[1].capturedAt)
    }

    func testArrangingByTimeMixesScreensAndIsRemembered() async throws {
        for (second, screenName) in ["LoginViewController", "AccountsView", "LoginViewController"].enumerated() {
            _ = try await library.add(
                ScreenshotLibraryTests.image,
                capturedAt: Date(timeIntervalSince1970: 1_000_000 + Double(second)),
                trackedScreenName: screenName
            )
        }
        let viewModel = CapturesViewModel(library: library, activation: activation, userDefaults: userDefaults)
        XCTAssertEqual(viewModel.visibleScreenshots.prefix(3).map(\.title), ["Login", "Login", "Accounts"])

        viewModel.arrangement = .byTime
        XCTAssertEqual(viewModel.visibleScreenshots.prefix(3).map(\.title), ["Login", "Accounts", "Login"])

        viewModel.beginSelection()
        viewModel.beginSlideSelection(at: viewModel.visibleScreenshots[0].id)
        viewModel.extendSlideSelection(to: viewModel.visibleScreenshots[1].id)
        XCTAssertEqual(viewModel.selectedScreenshots.map(\.title), ["Login", "Accounts"])

        let reopenedViewModel = CapturesViewModel(library: library, activation: activation, userDefaults: userDefaults)
        XCTAssertEqual(reopenedViewModel.arrangement, .byTime)
    }

    func testSelectingAScreenOnlyChangesItsOwnScreenshots() async throws {
        let loginScreenshot = try await addScreenshot(ofScreenNamed: "LoginViewController")
        let viewModel = CapturesViewModel(library: library, activation: activation, userDefaults: userDefaults)
        let (login, untitled) = (viewModel.sections[0], viewModel.sections[1])

        viewModel.beginSelection(of: untitled)
        XCTAssertTrue(viewModel.isSelecting)
        XCTAssertEqual(viewModel.selectedIDs, untitled.screenshotIDs)
        XCTAssertFalse(viewModel.isSelected(login))

        viewModel.toggleSelection(of: login)
        XCTAssertTrue(viewModel.isEverythingSelected)

        viewModel.toggleSelection(of: untitled)
        XCTAssertEqual(viewModel.selectedIDs, [loginScreenshot.id])
    }

    func testAPartlySelectedScreenBecomesFullySelected() {
        let viewModel = CapturesViewModel(library: library, activation: activation, userDefaults: userDefaults)
        viewModel.beginSelection()
        viewModel.handleTap(on: viewModel.visibleScreenshots[1])

        viewModel.toggleSelection(of: viewModel.sections[0])

        XCTAssertTrue(viewModel.isEverythingSelected)
    }

    func testSelectingShowsEveryScreenshotThenRestoresTheCollapsedScreen() {
        let viewModel = CapturesViewModel(library: library, activation: activation, userDefaults: userDefaults)
        let section = viewModel.sections[0]
        XCTAssertFalse(viewModel.isExpanded(section))

        viewModel.beginSelection()
        XCTAssertTrue(viewModel.isExpanded(section))
        viewModel.endSelection()
        XCTAssertFalse(viewModel.isExpanded(section))

        viewModel.toggleExpansion(of: section)
        XCTAssertTrue(viewModel.isExpanded(section))
    }

    func testOnlyAScreenWithSeveralScreenshotsHasASummary() async throws {
        let loginScreenshot = try await addScreenshot(ofScreenNamed: "LoginViewController")
        let viewModel = CapturesViewModel(library: library, activation: activation, userDefaults: userDefaults)

        XCTAssertEqual(viewModel.sections[0].onlyScreenshot, loginScreenshot)
        XCTAssertNil(viewModel.sections[0].summary)
        XCTAssertNil(viewModel.sections[1].onlyScreenshot)
        XCTAssertEqual(viewModel.sections[1].summary?.hasPrefix("3 screenshots · "), true)
    }

    func testSlidingSelectsEveryCrossedScreenshotAndShrinksWhenComingBack() {
        let viewModel = CapturesViewModel(library: library, activation: activation, userDefaults: userDefaults)
        let ids = viewModel.visibleScreenshots.map(\.id)
        viewModel.beginSelection()

        viewModel.beginSlideSelection(at: ids[0])
        viewModel.extendSlideSelection(to: ids[2])
        XCTAssertEqual(viewModel.selectedIDs, Set(ids))

        viewModel.extendSlideSelection(to: ids[1])
        viewModel.endSlideSelection()
        XCTAssertEqual(viewModel.selectedIDs, [ids[0], ids[1]])
    }

    func testSlidingFromASelectedScreenshotDeselects() {
        let viewModel = CapturesViewModel(library: library, activation: activation, userDefaults: userDefaults)
        let ids = viewModel.visibleScreenshots.map(\.id)
        viewModel.beginSelection()
        viewModel.toggleSelectAll()

        viewModel.beginSlideSelection(at: ids[2])
        viewModel.extendSlideSelection(to: ids[1])

        XCTAssertEqual(viewModel.selectedIDs, [ids[0]])
    }

    func testTheSummaryCountsWhatIsNotSharedYet() {
        let viewModel = CapturesViewModel(library: library, activation: activation, userDefaults: userDefaults)
        XCTAssertTrue(viewModel.summary.hasSuffix("3 not shared yet"))

        viewModel.share([library.screenshots[0]])
        viewModel.markAsShared(viewModel.shareItem!)
        XCTAssertTrue(viewModel.summary.hasSuffix("2 not shared yet"))
        XCTAssertEqual(viewModel.deactivationMessage, "3 screenshots will be deleted, 2 not shared yet.")

        viewModel.saveNote("Wrong balance", on: library.screenshots[0])
        XCTAssertTrue(viewModel.summary.hasSuffix("3 not shared yet"))
    }

    func testAnActionRequestedFromTheThumbnailStartsOnceLoaded() async {
        let requested = library.screenshots[1]
        let viewModel = CapturesViewModel(
            library: library,
            activation: activation,
            actionRequest: ScreenshotActionRequest(screenshotID: requested.id, action: .editNote)
        )

        await viewModel.load()

        XCTAssertEqual(viewModel.noteTarget, requested)
        XCTAssertNil(viewModel.viewerItem)
    }

    func testTappingWhileSelectingTogglesTheSelectionInsteadOfOpening() {
        let viewModel = CapturesViewModel(library: library, activation: activation, userDefaults: userDefaults)
        let screenshot = library.screenshots[1]
        viewModel.beginSelection()

        viewModel.handleTap(on: screenshot)
        XCTAssertEqual(viewModel.selectedScreenshots, [screenshot])
        XCTAssertNil(viewModel.viewerItem)

        viewModel.handleTap(on: screenshot)
        XCTAssertTrue(viewModel.selectedScreenshots.isEmpty)
    }

    func testOnlyTheSelectionIsShared() {
        let viewModel = CapturesViewModel(library: library, activation: activation, userDefaults: userDefaults)
        viewModel.beginSelection()
        viewModel.handleTap(on: library.screenshots[0])
        viewModel.handleTap(on: library.screenshots[2])

        viewModel.shareSelection()

        XCTAssertEqual(viewModel.shareItem?.fileURLs, [library.screenshots[0].fileURL, library.screenshots[2].fileURL])
    }

    func testSelectAllThenDeselectAll() {
        let viewModel = CapturesViewModel(library: library, activation: activation, userDefaults: userDefaults)
        viewModel.beginSelection()

        viewModel.toggleSelectAll()
        XCTAssertTrue(viewModel.isEverythingSelected)

        viewModel.toggleSelectAll()
        XCTAssertTrue(viewModel.selectedScreenshots.isEmpty)
    }

    func testUndoneDeletionKeepsTheFiles() {
        let viewModel = CapturesViewModel(library: library, activation: activation, userDefaults: userDefaults)
        let deleted = library.screenshots[0]

        viewModel.delete([deleted])
        XCTAssertFalse(viewModel.visibleScreenshots.contains(deleted))
        XCTAssertEqual(viewModel.deletionMessage, "1 screenshot deleted")

        viewModel.undoDeletion()

        XCTAssertTrue(viewModel.visibleScreenshots.contains(deleted))
        XCTAssertTrue(FileManager.default.fileExists(atPath: deleted.fileURL.path))
    }

    func testCommittedDeletionRemovesTheFiles() async {
        let viewModel = CapturesViewModel(library: library, activation: activation, userDefaults: userDefaults)
        let deleted = library.screenshots[0]
        viewModel.delete([deleted])

        viewModel.commitPendingDeletion()
        let deletion = expectation(for: NSPredicate { _, _ in viewModel.pendingDeletion.isEmpty }, evaluatedWith: nil)
        await fulfillment(of: [deletion], timeout: 2)

        XCTAssertEqual(library.screenshots.count, 2)
        XCTAssertFalse(FileManager.default.fileExists(atPath: deleted.fileURL.path))
    }

    func testASecondDeletionCommitsTheFirstAndStaysUndoable() async {
        let viewModel = CapturesViewModel(library: library, activation: activation, userDefaults: userDefaults)
        let first = library.screenshots[0]
        let second = library.screenshots[1]
        let library = library!

        viewModel.delete([first])
        viewModel.delete([second])
        let firstDeletion = expectation(for: NSPredicate { _, _ in library.screenshots.count == 2 }, evaluatedWith: nil)
        await fulfillment(of: [firstDeletion], timeout: 2)

        XCTAssertEqual(viewModel.pendingDeletion, [second])
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.fileURL.path))
    }

    func testScreenshotsAreActiveUntilTurnedOffAndTheChoiceIsRemembered() async throws {
        XCTAssertTrue(activation.isActive)

        try await activation.deactivate()
        XCTAssertFalse(makeActivation().isActive)

        activation.activate()
        XCTAssertTrue(makeActivation().isActive)
    }

    func testTurningOffAsksBeforeDeletingScreenshots() async {
        let viewModel = CapturesViewModel(library: library, activation: activation, userDefaults: userDefaults)
        let deletedURLs = library.screenshots.map(\.fileURL)

        viewModel.setCaptureActive(false)
        XCTAssertTrue(viewModel.isDeactivationConfirmationPresented)
        XCTAssertTrue(viewModel.isCaptureActive)
        XCTAssertEqual(viewModel.deactivationMessage, "3 screenshots will be deleted, 3 not shared yet.")
        XCTAssertEqual(library.screenshots.count, 3)

        viewModel.deactivateCapture()
        let deactivation = expectation(for: NSPredicate { _, _ in !viewModel.isCaptureActive }, evaluatedWith: nil)
        await fulfillment(of: [deactivation], timeout: 2)

        XCTAssertTrue(library.screenshots.isEmpty)
        XCTAssertFalse(deletedURLs.contains { FileManager.default.fileExists(atPath: $0.path) })
    }

    func testTurningOffWithoutScreenshotsNeedsNoConfirmation() async throws {
        try await library.deleteAll()
        let viewModel = CapturesViewModel(library: library, activation: activation, userDefaults: userDefaults)

        viewModel.setCaptureActive(false)
        let deactivation = expectation(for: NSPredicate { _, _ in !viewModel.isCaptureActive }, evaluatedWith: nil)
        await fulfillment(of: [deactivation], timeout: 2)

        XCTAssertFalse(viewModel.isDeactivationConfirmationPresented)
    }

    func testTheArchiveStartsWithTheSelectionOrWithEveryScreenshot() {
        let viewModel = CapturesViewModel(library: library, activation: activation, userDefaults: userDefaults)

        viewModel.shareArchive()
        XCTAssertNil(viewModel.archiveRequest?.selectedScreenshotIDs)

        viewModel.beginSelection()
        viewModel.handleTap(on: library.screenshots[1])
        viewModel.shareArchive()
        XCTAssertEqual(viewModel.archiveRequest?.selectedScreenshotIDs, [library.screenshots[1].id])
    }

    func testTheRequestedScreenshotOpensOnceLoaded() async {
        let requested = library.screenshots[1]
        let viewModel = CapturesViewModel(
            library: library,
            activation: activation,
            actionRequest: ScreenshotActionRequest(screenshotID: requested.id, action: .open)
        )

        await viewModel.load()
        XCTAssertEqual(viewModel.viewerItem?.initialIndex, 1)

        viewModel.viewerItem = nil
        await viewModel.load()
        XCTAssertNil(viewModel.viewerItem)
    }

    func testARequestReceivedWhileOpenIsPerformedEachTime() async {
        let viewModel = CapturesViewModel(library: library, activation: activation, userDefaults: userDefaults)
        await viewModel.load()
        let requested = viewModel.visibleScreenshots[1]
        viewModel.beginSelection()

        for _ in 1...2 {
            viewModel.receive(ScreenshotActionRequest(screenshotID: requested.id, action: .editNote))
            XCTAssertEqual(viewModel.noteTarget, requested)
            XCTAssertFalse(viewModel.isSelecting)
            viewModel.noteTarget = nil
        }
    }

    private func addScreenshot(ofScreenNamed screenName: String) async throws -> CapturedScreenshot {
        try await library.add(
            ScreenshotLibraryTests.image,
            capturedAt: Date(timeIntervalSince1970: 1_000_000),
            trackedScreenName: screenName
        )
    }

    private func makeActivation() -> ScreenshotCaptureActivation {
        ScreenshotCaptureActivation(
            library: library,
            archiveWriter: SessionArchiveWriter(archivesDirectory: directory.appendingPathComponent("Archives", isDirectory: true)),
            userDefaults: userDefaults
        )
    }
}
