import XCTest
import UIKit
@testable import DiagnosticSDK

@MainActor
final class ScreenshotLibraryTests: XCTestCase {

    private var directory: URL!
    private var library: ScreenshotLibrary!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        library = makeLibrary(sessionID: "current")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testAMissingDirectoryIsAnEmptyLibrary() async {
        await library.refresh()

        XCTAssertTrue(library.screenshots.isEmpty)
    }

    func testScreenshotsOfTheCurrentSessionAreLoadedFromDiskNewestFirst() async throws {
        _ = try await library.add(Self.image, capturedAt: Date(timeIntervalSince1970: 1_000), trackedScreenName: "Bank.AccountsViewController")
        _ = try await library.add(Self.image, capturedAt: Date(timeIntervalSince1970: 2_000), trackedScreenName: nil)

        let reloadedLibrary = makeLibrary(sessionID: "current")
        await reloadedLibrary.refresh()

        XCTAssertEqual(reloadedLibrary.screenshots, library.screenshots)
        XCTAssertEqual(reloadedLibrary.screenshots.map(\.screenName), [nil, "AccountsViewController"])
        XCTAssertEqual(reloadedLibrary.screenshots.map(\.capturedAt.timeIntervalSince1970), [2_000, 1_000])
        XCTAssertTrue(reloadedLibrary.screenshots.allSatisfy { $0.byteCount > 0 })
    }

    func testScreenshotsOfEndedSessionsAreDeletedAndTheCurrentOnesKept() async throws {
        let endedSessionLibrary = makeLibrary(sessionID: "ended")
        let ended = try await endedSessionLibrary.add(Self.image, capturedAt: Date(timeIntervalSince1970: 1_000), trackedScreenName: nil)
        let current = try await library.add(Self.image, capturedAt: Date(timeIntervalSince1970: 2_000), trackedScreenName: nil)

        await library.deleteEndedSessions()
        await library.refresh()

        XCTAssertFalse(FileManager.default.fileExists(atPath: ended.fileURL.path))
        XCTAssertEqual(library.screenshots, [current])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["current"])
    }

    func testANewSessionStartsWithoutTheScreenshotsOfThePreviousOne() async throws {
        _ = try await library.add(Self.image, capturedAt: Date(), trackedScreenName: nil)

        let nextSessionLibrary = makeLibrary(sessionID: "next")
        await nextSessionLibrary.refresh()

        XCTAssertTrue(nextSessionLibrary.screenshots.isEmpty)
    }

    func testClearingTheLiveRequestsKeepsTheSameSession() {
        let store = DiagnosticSessionStore()
        let sessionID = store.currentSessionID

        store.clearCurrentSessionContent()

        XCTAssertEqual(store.makeSnapshot().sessionId, sessionID)
        XCTAssertEqual(store.currentSessionID, sessionID)
    }

    func testDeletingRemovesOnlyTheGivenScreenshots() async throws {
        let kept = try await library.add(Self.image, capturedAt: Date(timeIntervalSince1970: 1_000), trackedScreenName: nil)
        let deleted = try await library.add(Self.image, capturedAt: Date(timeIntervalSince1970: 2_000), trackedScreenName: nil)

        try await library.delete([deleted])

        XCTAssertEqual(library.screenshots, [kept])
        XCTAssertFalse(FileManager.default.fileExists(atPath: deleted.fileURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.fileURL.path))
    }

    func testNotesAndSharedMarksSurviveARefresh() async throws {
        let screenshot = try await library.add(Self.image, capturedAt: Date(timeIntervalSince1970: 1_000), trackedScreenName: nil)
        library.setNote("  Wrong balance \n", forScreenshotWithID: screenshot.id)
        library.markAsShared(library.screenshots)

        await library.refresh()

        XCTAssertEqual(library.screenshots[0].note, "Wrong balance")
        XCTAssertTrue(library.screenshots[0].isShared)
    }

    func testAnAnnotatedImageReplacesTheFileAndKeepsItsNote() async throws {
        let screenshot = try await library.add(Self.image, capturedAt: Date(timeIntervalSince1970: 1_000), trackedScreenName: nil)
        library.setNote("Wrong balance", forScreenshotWithID: screenshot.id)
        library.markAsShared(library.screenshots)
        let annotatedImage = try XCTUnwrap(UIImage(systemName: "star"))

        try await library.replaceImage(of: screenshot, with: annotatedImage)

        let replaced = library.screenshots[0]
        XCTAssertEqual(replaced.id, screenshot.id)
        XCTAssertEqual(replaced.note, "Wrong balance")
        XCTAssertFalse(replaced.isShared)
        XCTAssertNotEqual(replaced.byteCount, screenshot.byteCount)
    }

    func testUnrelatedFilesAreIgnored() async throws {
        let sessionDirectory = directory.appendingPathComponent("current", isDirectory: true)
        try FileManager.default.createDirectory(at: sessionDirectory, withIntermediateDirectories: true)
        try Data("text".utf8).write(to: sessionDirectory.appendingPathComponent("notes.txt"))
        try Data("image".utf8).write(to: sessionDirectory.appendingPathComponent("photo.jpg"))

        await library.refresh()

        XCTAssertTrue(library.screenshots.isEmpty)
    }

    func testTheScreenshotDirectoryIsExcludedFromBackups() async throws {
        _ = try await library.add(Self.image, capturedAt: Date(), trackedScreenName: nil)

        let resourceValues = try URL(fileURLWithPath: directory.path).resourceValues(forKeys: [.isExcludedFromBackupKey])

        XCTAssertEqual(resourceValues.isExcludedFromBackup, true)
    }

    func testThumbnailsAreDownsampled() async throws {
        let screenshot = try await library.add(Self.image, capturedAt: Date(), trackedScreenName: nil)

        let thumbnail = await ScreenshotThumbnailLoader().thumbnail(for: screenshot, maximumPixelSize: 50)

        XCTAssertEqual(thumbnail?.size, CGSize(width: 25, height: 50))
    }

    private func makeLibrary(sessionID: String) -> ScreenshotLibrary {
        ScreenshotLibrary(fileStore: ScreenshotFileStore(rootDirectory: directory, sessionID: sessionID))
    }

    static let image: UIImage = {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 100, height: 200), format: format).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 100, height: 200))
        }
    }()
}
