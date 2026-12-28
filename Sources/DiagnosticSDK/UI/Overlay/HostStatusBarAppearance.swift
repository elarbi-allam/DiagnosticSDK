import Combine
import UIKit

#if canImport(DiagnosticSDKObjC)
import DiagnosticSDKObjC
#endif

protocol StatusBarFollowingController: UIViewController {}

extension StatusBarFollowingController {

    func followHostStatusBarUpdates() -> AnyCancellable {
        NotificationCenter.default
            .publisher(for: .DiagnosticSDKStatusBarAppearanceUpdate)
            .filter { !($0.object is StatusBarFollowingController) }
            .sink { [weak self] _ in self?.setNeedsStatusBarAppearanceUpdate() }
    }
}

@MainActor
enum HostStatusBarAppearance {

    static func style(behind overlayController: UIViewController) -> UIStatusBarStyle {
        controller(behind: overlayController, child: \.childForStatusBarStyle)?.preferredStatusBarStyle ?? .default
    }

    static func isHidden(behind overlayController: UIViewController) -> Bool {
        controller(behind: overlayController, child: \.childForStatusBarHidden)?.prefersStatusBarHidden ?? false
    }

    private static func controller(
        behind overlayController: UIViewController,
        child: (UIViewController) -> UIViewController?
    ) -> UIViewController? {
        let windowScene = overlayController.viewIfLoaded?.window?.windowScene ?? HostWindowCatalog.foregroundWindowScene()
        let hostWindows = windowScene.map(HostWindowCatalog.hostWindows(in:)) ?? []
        return hostWindows
            .filter { $0.rootViewController != nil }
            .max { $0.windowLevel < $1.windowLevel }?
            .rootViewController
            .map { controllerDecidingAppearance(startingAt: $0, child: child) }
    }

    static func controllerDecidingAppearance(
        startingAt rootController: UIViewController,
        child: (UIViewController) -> UIViewController?
    ) -> UIViewController {
        var decidingController = rootController
        while let nextController = presentedControllerDecidingAppearance(over: decidingController) ?? child(decidingController) {
            decidingController = nextController
        }
        return decidingController
    }

    private static func presentedControllerDecidingAppearance(over controller: UIViewController) -> UIViewController? {
        guard let presentedController = controller.presentedViewController, !presentedController.isBeingDismissed else { return nil }
        let decidesAppearance = presentedController.modalPresentationStyle == .fullScreen
            || presentedController.modalPresentationCapturesStatusBarAppearance
        return decidesAppearance ? presentedController : nil
    }
}
