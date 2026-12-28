import UIKit

@MainActor
enum HostInterfaceOrientations {

    private static let presentationStylesDecidingOrientations: Set<UIModalPresentationStyle> = [
        .fullScreen, .overFullScreen, .currentContext, .custom
    ]

    static func supported(behind overlayController: UIViewController) -> UIInterfaceOrientationMask? {
        HostWindowCatalog.topHostRootViewController(behind: overlayController)
            .map { controllerDecidingOrientations(startingAt: $0).supportedInterfaceOrientations }
    }

    static func controllerDecidingOrientations(startingAt rootController: UIViewController) -> UIViewController {
        var decidingController = rootController
        while let presentedController = decidingController.presentedViewController,
              !presentedController.isBeingDismissed,
              presentationStylesDecidingOrientations.contains(presentedController.modalPresentationStyle) {
            decidingController = presentedController
        }
        return decidingController
    }
}
