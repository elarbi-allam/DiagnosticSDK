import Combine
import SwiftUI
import UIKit

final class DiagnosticOverlayHostingController<Content: View>: UIHostingController<Content>, HostFollowingController {

    private var hostStatusBarSubscription: AnyCancellable?
    private var hostOrientationSubscription: AnyCancellable?

    override var preferredStatusBarStyle: UIStatusBarStyle {
        HostStatusBarAppearance.style(behind: self)
    }

    override var prefersStatusBarHidden: Bool {
        HostStatusBarAppearance.isHidden(behind: self)
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        HostInterfaceOrientations.supported(behind: self) ?? super.supportedInterfaceOrientations
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        hostStatusBarSubscription = followHostStatusBarUpdates()
        hostOrientationSubscription = followHostOrientationUpdates()
    }
}
