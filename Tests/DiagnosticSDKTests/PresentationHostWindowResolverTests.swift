import UIKit
import XCTest
@testable import DiagnosticSDK

final class PresentationHostWindowResolverTests: XCTestCase {

    private let resolver = PresentationHostWindowResolver()

    func testPrefersHostOverlayShowingPresentationOverKeyWindow() {
        let mainWindow = PresentationHostCandidateStub(isKeyWindow: true)
        let hostOverlay = PresentationHostCandidateStub(windowLevel: .alert + 1, hasPresentedViewController: true)

        let presentationHost = resolver.resolvePresentationHost(among: [mainWindow, hostOverlay])

        XCTAssertIdentical(presentationHost, hostOverlay)
    }

    func testPrefersHighestHostOverlayShowingPresentation() {
        let lowerHostOverlay = PresentationHostCandidateStub(windowLevel: .statusBar, hasPresentedViewController: true)
        let higherHostOverlay = PresentationHostCandidateStub(windowLevel: .alert + 1, hasPresentedViewController: true)

        let presentationHost = resolver.resolvePresentationHost(among: [higherHostOverlay, lowerHostOverlay])

        XCTAssertIdentical(presentationHost, higherHostOverlay)
    }

    func testIgnoresPassiveHostOverlay() {
        let mainWindow = PresentationHostCandidateStub(isKeyWindow: true)
        let passiveHostOverlay = PresentationHostCandidateStub(windowLevel: .alert + 1)

        let presentationHost = resolver.resolvePresentationHost(among: [passiveHostOverlay, mainWindow])

        XCTAssertIdentical(presentationHost, mainWindow)
    }

    func testIgnoresPresentationOnNormalLevelWhenSelectingOverlay() {
        let keyWindow = PresentationHostCandidateStub(windowLevel: .statusBar, isKeyWindow: true)
        let mainWindowWithModal = PresentationHostCandidateStub(hasPresentedViewController: true)

        let presentationHost = resolver.resolvePresentationHost(among: [mainWindowWithModal, keyWindow])

        XCTAssertIdentical(presentationHost, keyWindow)
    }

    func testFallsBackToNormalLevelWindowWhenNoCandidateIsKey() {
        let passiveHostOverlay = PresentationHostCandidateStub(windowLevel: .alert + 1)
        let mainWindow = PresentationHostCandidateStub()

        let presentationHost = resolver.resolvePresentationHost(among: [passiveHostOverlay, mainWindow])

        XCTAssertIdentical(presentationHost, mainWindow)
    }

    func testFallsBackToFirstCandidateWhenNoneIsKeyOrNormalLevel() {
        let firstHostOverlay = PresentationHostCandidateStub(windowLevel: .statusBar)
        let secondHostOverlay = PresentationHostCandidateStub(windowLevel: .alert)

        let presentationHost = resolver.resolvePresentationHost(among: [firstHostOverlay, secondHostOverlay])

        XCTAssertIdentical(presentationHost, firstHostOverlay)
    }

    func testIgnoresCandidatesWithoutRootViewController() {
        let emptyKeyWindow = PresentationHostCandidateStub(isKeyWindow: true, hasRootViewController: false)
        let mainWindow = PresentationHostCandidateStub()

        let presentationHost = resolver.resolvePresentationHost(among: [emptyKeyWindow, mainWindow])

        XCTAssertIdentical(presentationHost, mainWindow)
    }

    func testReturnsNilWithoutCandidates() {
        let presentationHost = resolver.resolvePresentationHost(among: [PresentationHostCandidateStub]())

        XCTAssertNil(presentationHost)
    }
}

@MainActor
final class HostStatusBarAppearanceTests: XCTestCase {

    func testTheHostChildChosenForTheStatusBarDecidesItsAppearance() {
        let child = UIViewController()
        let container = StatusBarContainerViewController(statusBarChild: child)

        let decidingController = HostStatusBarAppearance.controllerDecidingAppearance(startingAt: container, child: \.childForStatusBarStyle)

        XCTAssertIdentical(decidingController, child)
    }

    func testAHostWithoutChildDecidesItself() {
        let host = UIViewController()

        XCTAssertIdentical(HostStatusBarAppearance.controllerDecidingAppearance(startingAt: host, child: \.childForStatusBarHidden), host)
    }
}

private final class StatusBarContainerViewController: UIViewController {

    private let statusBarChild: UIViewController

    init(statusBarChild: UIViewController) {
        self.statusBarChild = statusBarChild
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var childForStatusBarStyle: UIViewController? { statusBarChild }
}

@MainActor
final class ScreenTrackingTests: XCTestCase {

    override func setUp() {
        super.setUp()
        DiagnosticSDKBootstrapper.start()
    }

    func testLeavingASheetRestoresTheScreenStillVisibleBehindIt() throws {
        let host = try makeHostController(named: "TrackingHomeViewController")
        let sheet = try makeHostController(named: "TrackingSheetViewController")

        host.viewWillAppear(false)
        sheet.viewWillAppear(false)
        XCTAssertEqual(DiagnosticContext.shared.currentScreen, "TrackingSheetViewController")
        sheet.viewDidDisappear(false)

        XCTAssertEqual(DiagnosticContext.shared.currentScreen, "TrackingHomeViewController")
        host.viewDidDisappear(false)
    }

    func testAScreenLoadedWithoutAppearingGivesItsPlaceBack() throws {
        let host = try makeHostController(named: "TrackingVisibleViewController")
        let preloaded = try makeHostController(named: "TrackingPreloadedViewController")

        host.viewWillAppear(false)
        preloaded.viewDidLoad()
        XCTAssertEqual(DiagnosticContext.shared.currentScreen, "TrackingPreloadedViewController")

        let restored = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in DiagnosticContext.shared.currentScreen == "TrackingVisibleViewController" },
            object: nil
        )
        wait(for: [restored], timeout: 5)
        host.viewDidDisappear(false)
    }

    func testHostScreensAreTrackedWhateverTheirPrefix() throws {
        for screenName in ["SHTrackingViewController", "PKTrackingViewController", "UITrackingViewController", "SiriTrackingViewController"] {
            let host = try makeHostController(named: screenName)
            host.viewWillAppear(false)
            XCTAssertEqual(DiagnosticContext.shared.currentScreen, screenName)
            host.viewDidDisappear(false)
        }
    }

    private func makeHostController(named className: String) throws -> UIViewController {
        let controllerClass: AnyClass = try XCTUnwrap(NSClassFromString(className) ?? registerControllerClass(named: className))
        return try XCTUnwrap(controllerClass as? UIViewController.Type).init()
    }

    private func registerControllerClass(named className: String) -> AnyClass? {
        guard let controllerClass = objc_allocateClassPair(UIViewController.self, className, 0) else { return nil }
        objc_registerClassPair(controllerClass)
        return controllerClass
    }
}

private final class PresentationHostCandidateStub:PresentationHostCandidate {

    let windowLevel: UIWindow.Level
    let isKeyWindow: Bool
    let hasRootViewController: Bool
    let hasPresentedViewController: Bool

    init(
        windowLevel: UIWindow.Level = .normal,
        isKeyWindow: Bool = false,
        hasRootViewController: Bool = true,
        hasPresentedViewController: Bool = false
    ) {
        self.windowLevel = windowLevel
        self.isKeyWindow = isKeyWindow
        self.hasRootViewController = hasRootViewController
        self.hasPresentedViewController = hasPresentedViewController
    }
}
