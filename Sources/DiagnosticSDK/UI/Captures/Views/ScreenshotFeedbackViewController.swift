import Combine
import UIKit

final class ScreenshotFeedbackViewController: UIViewController, HostFollowingController {

    private enum Metrics {
        static let margin: CGFloat = 16
        static let flashOpacity: CGFloat = 0.65
    }

    private var hostStatusBarSubscription: AnyCancellable?
    private var hostOrientationSubscription: AnyCancellable?

    private lazy var flashView: UIView = {
        let flashView = UIView()
        flashView.backgroundColor = .white
        flashView.alpha = 0
        flashView.isUserInteractionEnabled = false
        return flashView
    }()

    private lazy var failureView = ScreenshotFailureView()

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
        view.addSubview(flashView)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        flashView.frame = view.bounds
    }

    func showCaptureFlash() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        flashView.alpha = Metrics.flashOpacity
        UIView.animate(withDuration: 0.3, delay: 0, options: .curveEaseOut) {
            self.flashView.alpha = 0
        }
    }

    func showFailure(title: String, reason: String) {
        failureView.show(title: title, reason: reason)
        guard failureView.superview == nil else { return }
        failureView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(failureView)
        NSLayoutConstraint.activate([
            failureView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            failureView.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor, constant: Metrics.margin),
            failureView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -Metrics.margin)
        ])
    }
}
