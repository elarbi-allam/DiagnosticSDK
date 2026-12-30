import Combine
import UIKit

final class ScreenshotButtonViewController: UIViewController, HostFollowingController {

    private enum Metrics {
        static let touchMargin: CGFloat = 6
        static let snapDuration: TimeInterval = 0.35
    }

    var onCapture: (() -> Void)?
    var onOpenCaptures: (() -> Void)?
    var onTurnOff: (() -> Void)?
    var onInteractiveFrameChange: ((CGRect) -> Void)?

    private(set) var position: DiagnosticScreenshotButtonPosition

    private let button: DiagnosticScreenshotButton
    private let positionStore: ScreenshotButtonPositionStore?
    private var isDragging = false
    private var isMenuVisible = false {
        didSet { publishInteractiveFrame() }
    }
    private var hostStatusBarSubscription: AnyCancellable?
    private var hostOrientationSubscription: AnyCancellable?

    init(configuration: DiagnosticConfiguration) {
        button = DiagnosticScreenshotButton(
            diameter: DiagnosticScreenshotButtonPlacement.diameter(besideFloatingButtonOf: configuration.floatingButtonSize),
            style: DiagnosticFloatingButtonStyle(presence: .always, configuration: configuration)
        )
        positionStore = configuration.floatingButtonPersistsPosition ? ScreenshotButtonPositionStore() : nil
        position = positionStore?.load() ?? .initial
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

    private var placement: DiagnosticScreenshotButtonPlacement {
        DiagnosticScreenshotButtonPlacement(diameter: button.bounds.width, bounds: view.bounds, safeAreaInsets: view.safeAreaInsets)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        hostStatusBarSubscription = followHostStatusBarUpdates()
        hostOrientationSubscription = followHostOrientationUpdates()
        view.addSubview(button)
        button.isPointerInteractionEnabled = true
        button.addTarget(self, action: #selector(handleTap), for: .touchUpInside)
        button.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(handlePan)))
        button.addInteraction(UIContextMenuInteraction(delegate: self))
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard !isDragging else { return }
        button.center = placement.center(at: position)
        publishInteractiveFrame()
    }

    func setScreenshotCount(_ screenshotCount: Int) {
        button.screenshotCount = screenshotCount
    }

    func setEnabled(_ isEnabled: Bool) {
        button.isEnabled = isEnabled
    }

    @objc private func handleTap() {
        onCapture?()
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began, .changed:
            isDragging = true
            let translation = gesture.translation(in: view)
            gesture.setTranslation(.zero, in: view)
            button.center = placement.clampedCenter(
                CGPoint(x: button.center.x + translation.x, y: button.center.y + translation.y)
            )
            publishInteractiveFrame()
        case .ended, .cancelled, .failed:
            isDragging = false
            snapToNearestEdge()
        default:
            break
        }
    }

    private func snapToNearestEdge() {
        position = placement.position(nearestTo: button.center)
        positionStore?.save(position)
        UIView.animate(
            withDuration: Metrics.snapDuration,
            delay: 0,
            usingSpringWithDamping: 0.8,
            initialSpringVelocity: 0,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.button.center = self.placement.center(at: self.position)
        }
        publishInteractiveFrame()
    }

    private func publishInteractiveFrame() {
        let buttonFrame = button.frame.insetBy(dx: -Metrics.touchMargin, dy: -Metrics.touchMargin)
        onInteractiveFrameChange?(isMenuVisible ? view.bounds : buttonFrame)
    }

    private func makeMenu() -> UIMenu {
        let openCaptures = UIAction(title: "View Captures", image: UIImage(systemName: "photo.on.rectangle")) { [weak self] _ in
            self?.onOpenCaptures?()
        }
        return UIMenu(children: [openCaptures, makeTurnOffElement()])
    }

    private func makeTurnOffElement() -> UIMenuElement {
        let title = "Turn Off"
        let image = UIImage(systemName: "camera.on.rectangle")
        let screenshotCount = button.screenshotCount
        guard screenshotCount > 0 else {
            return makeTurnOffAction(title: title, image: image)
        }
        let countTitle = screenshotCount == 1 ? "1 Screenshot" : "\(screenshotCount) Screenshots"
        return UIMenu(title: title, image: image, options: .destructive, children: [
            makeTurnOffAction(title: "Turn Off and Delete \(countTitle)", image: UIImage(systemName: "trash"))
        ])
    }

    private func makeTurnOffAction(title: String, image: UIImage?) -> UIAction {
        UIAction(title: title, subtitle: "Turn back on in Captures", image: image, attributes: .destructive) { [weak self] _ in
            self?.onTurnOff?()
        }
    }

    private func makeButtonPreview() -> UITargetedPreview {
        let parameters = UIPreviewParameters()
        parameters.backgroundColor = button.backgroundColor
        parameters.visiblePath = button.visiblePath
        return UITargetedPreview(view: button, parameters: parameters)
    }
}

extension ScreenshotButtonViewController: UIContextMenuInteractionDelegate {

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard !isDragging else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in self?.makeMenu() }
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        previewForHighlightingMenuWithConfiguration configuration: UIContextMenuConfiguration
    ) -> UITargetedPreview? {
        makeButtonPreview()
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
