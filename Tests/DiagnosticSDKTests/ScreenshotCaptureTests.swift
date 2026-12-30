import XCTest
@testable import DiagnosticSDK

final class ScreenshotCaptureTests: XCTestCase {

    func testScreenshotCaptureIsOnByDefault() {
        XCTAssertTrue(DiagnosticConfiguration().isScreenshotCaptureEnabled)
    }

    func testFileNameRoundTrip() throws {
        let fileName = ScreenshotFileName(capturedAt: Date(timeIntervalSince1970: 1_798_000_000.25), trackedScreenName: "Bank.My_AccountsView")

        let parsedFileName = try XCTUnwrap(ScreenshotFileName(text: fileName.text))

        XCTAssertEqual(parsedFileName.screenName, "My_AccountsView")
        XCTAssertEqual(parsedFileName.capturedAt.timeIntervalSince1970, fileName.capturedAt.timeIntervalSince1970, accuracy: 0.001)
    }

    func testScreenNamesAreReadable() {
        let readableNames = ["LoginViewController", "AccountDetailsView", "PINCodeScreen", "My_AccountsView", "View", "Étape2ViewController"]
            .map(ScreenNameFormatter.readableName)

        XCTAssertEqual(readableNames, ["Login", "Account Details", "PIN Code", "My Accounts", "View", "Étape2"])
    }

    func testUnsafeCharactersNeverReachTheFileName() {
        let fileName = ScreenshotFileName(capturedAt: Date(), trackedScreenName: "Bank./../List<Account>")

        XCTAssertEqual(fileName.screenName, "ListAccount")
        XCTAssertFalse(fileName.text.contains("/"))
    }

    func testTheScreenshotButtonStartsOnTheRightEdgeHalfwayDown() {
        XCTAssertEqual(placement.center(at: .initial), CGPoint(x: 362, y: 405))
    }

    func testADroppedScreenshotButtonReachesTheNearestEdgeAndStaysOnScreen() {
        XCTAssertEqual(placement.position(nearestTo: CGPoint(x: 100, y: 405)), .init(edge: .left, verticalRatio: 0.5))
        XCTAssertEqual(placement.position(nearestTo: CGPoint(x: 900, y: -50)), .init(edge: .right, verticalRatio: 0))
        XCTAssertEqual(placement.clampedCenter(CGPoint(x: 900, y: -50)), CGPoint(x: 362, y: 88))
    }

    func testTheScreenshotButtonPositionIsRemembered() throws {
        let suiteName = UUID().uuidString
        let userDefaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { userDefaults.removePersistentDomain(forName: suiteName) }
        let positionStore = ScreenshotButtonPositionStore(userDefaults: userDefaults)
        XCTAssertNil(positionStore.load())

        let position = DiagnosticScreenshotButtonPosition(edge: .left, verticalRatio: 0.25)
        positionStore.save(position)

        XCTAssertEqual(positionStore.load(), position)
    }

    private var placement: DiagnosticScreenshotButtonPlacement {
        DiagnosticScreenshotButtonPlacement(
            diameter: 44,
            bounds: CGRect(x: 0, y: 0, width: 400, height: 800),
            safeAreaInsets: UIEdgeInsets(top: 50, left: 0, bottom: 40, right: 0)
        )
    }
}
