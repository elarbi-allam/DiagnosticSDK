import Combine
import UIKit

final class ScreenshotPreviewViewController: UIViewController, HostFollowingController {

    enum Side {
        case left
        case right
    }

    private enum Metrics {
        static let maximumThumbnailDimension: CGFloat = 170
        static let margin: CGFloat = 16
        static let cornerRadius: CGFloat = 10
        static let borderWidth: CGFloat = 3
        static let flashOpacity: CGFloat = 0.65
    }

    static func thumbnailSize(for image: UIImage) -> CGSize {
        let ratio = Metrics.maximumThumbnailDimension / max(image.size.width, image.size.height, 1)
        return CGSize(width: image.size.width * ratio * image.scale, height: image.size.height * ratio * image.scale)
    }

    var onAction: ((ScreenshotAction) -> Void)?
    var onMenuVisibilityChange: ((Bool) -> Void)?
    var onDismiss: (() -> Void)?
    var onInteractiveFrameChange: ((CGRect) -> Void)?

    private let side: Side
    private var isMenuVisible = false {
        didSet {
            publishInteractiveFrame()
            onMenuVisibilityChange?(isMenuVisible)
        }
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

    private lazy var previewButton: UIButton = {
        let previewButton = UIButton(type: .custom)
        previewButton.isHidden = true
        previewButton.backgroundColor = .white
        previewButton.contentHorizontalAlignment = .fill
        previewButton.contentVerticalAlignment = .fill
        previewButton.imageView?.contentMode = .scaleAspectFill
        previewButton.imageView?.layer.cornerRadius = Metrics.cornerRadius
        previewButton.layer.cornerRadius = Metrics.cornerRadius
        previewButton.layer.borderColor = UIColor.white.cgColor
        previewButton.layer.borderWidth = Metrics.borderWidth
        previewButton.layer.shadowColor = UIColor.black.cgColor
        previewButton.layer.shadowOpacity = 0.3
        previewButton.layer.shadowRadius = 10
        previewButton.layer.shadowOffset = CGSize(width: 0, height: 4)
        previewButton.accessibilityIdentifier = "diagnostic.screenshotPreview"
        previewButton.accessibilityLabel = "Open the screenshot"
        previewButton.addTarget(self, action: #selector(handleTap), for: .touchUpInside)
        return previewButton
    }()

    private lazy var failureView = ScreenshotFailureView()

    init(side: Side) {
        self.side = side
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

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
        view.addSubview(previewButton)

        let dismissSwipe = UISwipeGestureRecognizer(target: self, action: #selector(handleDismissSwipe))
        dismissSwipe.direction = side == .left ? .left : .right
        previewButton.addGestureRecognizer(dismissSwipe)
        previewButton.addInteraction(UIContextMenuInteraction(delegate: self))
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        flashView.frame = view.bounds
        layoutPreview()
    }

    func showCaptureFlash() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        flashView.alpha = Metrics.flashOpacity
        UIView.animate(withDuration: 0.3, delay: 0, options: .curveEaseOut) {
            self.flashView.alpha = 0
        }
    }

    func showPreview(_ thumbnail: UIImage) {
        failureView.removeFromSuperview()
        previewButton.setImage(thumbnail, for: .normal)
        previewButton.isHidden = false
        layoutPreview()
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        previewButton.transform = CGAffineTransform(scaleX: 0.85, y: 0.85)
        UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 0.75, initialSpringVelocity: 0, options: .allowUserInteraction) {
            self.previewButton.transform = .identity
        }
    }

    func showFailure(title: String, reason: String) {
        previewButton.isHidden = true
        publishInteractiveFrame()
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

    private func layoutPreview() {
        guard !previewButton.isHidden, let thumbnailSize = previewButton.currentImage?.size else { return }
        let scale = Metrics.maximumThumbnailDimension / max(thumbnailSize.width, thumbnailSize.height, 1)
        let previewSize = CGSize(width: thumbnailSize.width * scale, height: thumbnailSize.height * scale)
        let availableFrame = view.bounds.inset(by: view.safeAreaInsets).insetBy(dx: Metrics.margin, dy: Metrics.margin)
        let previewFrame = CGRect(
            x: side == .left ? availableFrame.minX : availableFrame.maxX - previewSize.width,
            y: availableFrame.maxY - previewSize.height,
            width: previewSize.width,
            height: previewSize.height
        )
        previewButton.bounds.size = previewFrame.size
        previewButton.center = CGPoint(x: previewFrame.midX, y: previewFrame.midY)
        previewButton.layer.shadowPath = UIBezierPath(roundedRect: previewButton.bounds, cornerRadius: Metrics.cornerRadius).cgPath
        publishInteractiveFrame()
    }

    private func publishInteractiveFrame() {
        if isMenuVisible {
            onInteractiveFrameChange?(view.bounds)
        } else {
            onInteractiveFrameChange?(previewButton.isHidden ? .zero : previewButton.frame)
        }
    }

    @objc private func handleTap() {
        onAction?(.open)
    }

    @objc private func handleDismissSwipe() {
        onDismiss?()
    }
}

extension ScreenshotPreviewViewController: UIContextMenuInteractionDelegate {

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            UIMenu(children: ScreenshotAction.allCases.filter { $0 != .open }.map { action in
                UIAction(
                    title: action.title(hasNote: false),
                    image: UIImage(systemName: action.symbolName),
                    attributes: action == .delete ? .destructive : []
                ) { _ in
                    self?.onAction?(action)
                }
            })
        }
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willDisplayMenuFor configuration: UIContextMenuConfiguration,
        animator: UIContextMenuInteractionAnimating?
    ) {
        isMenuVisible = true
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willEndFor configuration: UIContextMenuConfiguration,
        animator: UIContextMenuInteractionAnimating?
    ) {
        isMenuVisible = false
    }
}
