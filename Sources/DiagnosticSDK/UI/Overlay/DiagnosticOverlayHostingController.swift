import Combine
import SwiftUI
import UIKit

final class DiagnosticOverlayHostingController<Content: View>: UIHostingController<Content>, StatusBarFollowingController {

    private var hostStatusBarSubscription: AnyCancellable?

    override var preferredStatusBarStyle: UIStatusBarStyle {
        HostStatusBarAppearance.style(behind: self)
    }

    override var prefersStatusBarHidden: Bool {
        HostStatusBarAppearance.isHidden(behind: self)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        hostStatusBarSubscription = followHostStatusBarUpdates()
    }
}
