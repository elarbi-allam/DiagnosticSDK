import Combine
import UIKit

/// Installs a draggable floating button in a dedicated overlay window,
/// as an alternative (or a complement) to the shake gesture.
///
/// Design constraints, in order of importance:
/// 1. The button lives in its own `UIWindow`: the host view hierarchy is never touched.
/// 2. The overlay window only accepts touches inside the button frame; every other
///    touch falls through to the application.
/// 3. The window is never made key, so the host keyboard and first responder are untouched.
enum DiagnosticFloatingButtonPresence {
    case always
    case whileReplaying
}

@MainActor
final class DiagnosticFloatingButtonCoordinator {

    static let shared = DiagnosticFloatingButtonCoordinator(replaySessionStatus: ReplayManager.shared)

    private let replaySessionStatus: ReplaySessionStatusProviding
    private var window: DiagnosticFloatingButtonWindow?
    private var observers: [NSObjectProtocol] = []
    private var replaySessionCancellable: AnyCancellable?
    private var isStarted = false
    private var isSuspended = false
    private var isReplaySessionRunning = false
    private var presence = DiagnosticFloatingButtonPresence.always
    private var isHiddenByUser = false
    private var replayReminderTask: Task<Void, Never>?
    private lazy var hostWindowStackObserver = HostWindowStackObserver { [weak self] in
        self?.restackOverlayWindow()
    }

    private var buttonController: DiagnosticFloatingButtonViewController? {
        window?.rootViewController as? DiagnosticFloatingButtonViewController
    }

    private init(replaySessionStatus: ReplaySessionStatusProviding) {
        self.replaySessionStatus = replaySessionStatus
    }

    // MARK: - Lifecycle

    /// Installs the button. Safe to call several times.
    func start(presence: DiagnosticFloatingButtonPresence) {
        guard !isStarted else { return }
        isStarted = true
        self.presence = presence
        observeReplaySession()
        hostWindowStackObserver.start()

        // Observers are registered *before* the first attempt, so an activation
        // happening in between is never missed.
        let center = NotificationCenter.default

        observers.append(
            center.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: .main) { _ in
                Task { @MainActor in
                    DiagnosticFloatingButtonCoordinator.shared.installWindowIfPossible()
                }
            }
        )
        // Applications without a scene manifest (legacy AppDelegate lifecycle) may
        // never post UIScene notifications: this one is always posted.
        observers.append(
            center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
                Task { @MainActor in
                    DiagnosticFloatingButtonCoordinator.shared.installWindowIfPossible()
                }
            }
        )
        observers.append(
            center.addObserver(forName: UIScene.didDisconnectNotification, object: nil, queue: .main) { notification in
                let scene = notification.object as? UIWindowScene
                Task { @MainActor in
                    DiagnosticFloatingButtonCoordinator.shared.handleSceneDisconnection(scene)
                }
            }
        )

        installWindowIfPossible()

        // Last resort: `start()` is usually called from didFinishLaunching, before the
        // host window exists. If nothing has activated shortly after, try again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            Task { @MainActor in
                DiagnosticFloatingButtonCoordinator.shared.installWindowIfPossible()
            }
        }
    }

    func stop() {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers.removeAll()
        hostWindowStackObserver.stop()
        replaySessionCancellable?.cancel()
        replaySessionCancellable = nil
        teardownWindow()
        isStarted = false
        isSuspended = false
        isReplaySessionRunning = false
        cancelReplayReminder()
    }

    /// Hides the button while the dashboard itself is on screen, so it never
    /// floats above its own sheet.
    ///
    /// The *view* is hidden, never the window: hiding a window that happens to
    /// host a presentation makes the presented controller unreachable and leaves
    /// the application frozen behind an invisible overlay.
    func setSuspended(_ suspended: Bool) {
        isSuspended = suspended
        if !suspended {
            isHiddenByUser = false
            cancelReplayReminder()
        }
        refreshButtonVisibility()
    }

    private var isButtonShown: Bool {
        !isSuspended && !isHiddenByUser && (presence == .always || isReplaySessionRunning)
    }

    private var hidingPolicy: DiagnosticFloatingButtonHidingPolicy {
        DiagnosticFloatingButtonHidingPolicy(style: DiagnosticFloatingButtonStyle(presence: presence, configuration: .current))
    }

    private func hideButton() {
        guard hidingPolicy.canBeHidden(isReplaySessionRunning: isReplaySessionRunning) else { return }
        isHiddenByUser = true
        scheduleReplayReminderIfNeeded()
        refreshButtonVisibility()
    }

    private func scheduleReplayReminderIfNeeded() {
        cancelReplayReminder()
        guard let revealDelay = hidingPolicy.revealDelay(isReplaySessionRunning: isReplaySessionRunning) else { return }
        replayReminderTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(revealDelay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.revealHiddenButton()
        }
    }

    private func cancelReplayReminder() {
        replayReminderTask?.cancel()
        replayReminderTask = nil
    }

    private func revealHiddenButton() {
        replayReminderTask = nil
        isHiddenByUser = false
        refreshButtonVisibility()
    }

    private func refreshButtonVisibility() {
        window?.rootViewController?.view.isHidden = !isButtonShown
        if isButtonShown {
            buttonController?.refreshInteractiveFrame()
        } else {
            window?.interactiveFrame = .zero
        }
    }

    private func observeReplaySession() {
        replaySessionCancellable = replaySessionStatus.replaySessionRunningPublisher
            .sink { [weak self] isReplaySessionRunning in
                self?.updateReplayIndicator(isReplaySessionRunning: isReplaySessionRunning)
            }
    }

    private func updateReplayIndicator(isReplaySessionRunning: Bool) {
        self.isReplaySessionRunning = isReplaySessionRunning
        cancelReplayReminder()
        if isReplaySessionRunning || !hidingPolicy.canBeHidden(isReplaySessionRunning: false) {
            isHiddenByUser = false
        }
        buttonController?.setReplayIndicatorVisible(isReplaySessionRunning)
        refreshButtonVisibility()
    }

    // MARK: - Window management

    private func installWindowIfPossible() {
        guard isStarted else { return }

        // An existing, still-valid window is kept as is.
        if let existing = window {
            let state = existing.windowScene?.activationState
            // Keep the window as long as it is attached to a usable scene.
            if state == nil || state == .foregroundActive || state == .foregroundInactive {
                return
            }
            teardownWindow()
        }

        let configuration = DiagnosticConfiguration.current
        let overlay: DiagnosticFloatingButtonWindow

        if let scene = HostWindowCatalog.foregroundWindowScene() {
            overlay = DiagnosticFloatingButtonWindow(windowScene: scene)
        } else if let hostWindow = HostWindowCatalog.firstHostWindowWithRootViewController() {
            // Application without scenes: mirror the host window's geometry.
            overlay = DiagnosticFloatingButtonWindow(frame: hostWindow.frame)
        } else {
            // No window anywhere yet — a later activation will call us back.
            print("ℹ️ [DiagnosticSDK] Floating button: no window available yet, will retry")
            return
        }

        overlay.backgroundColor = .clear
        overlay.stackAboveHostWindows(using: .floatingButton)

        let controller = DiagnosticFloatingButtonViewController(
            configuration: configuration,
            style: DiagnosticFloatingButtonStyle(presence: presence, configuration: configuration)
        )
        controller.onInteractiveFrameChange = { [weak overlay] frame in
            overlay?.interactiveFrame = frame
        }
        controller.onTap = {
            DiagnosticUIManager.shared.presentDashboard()
        }
        controller.onHideRequest = { [weak self] in
            self?.hideButton()
        }

        overlay.rootViewController = controller
        // Deliberately not `makeKeyAndVisible`: the host keeps key window status.
        overlay.isHidden = false
        window = overlay
        controller.setReplayIndicatorVisible(isReplaySessionRunning)
        refreshButtonVisibility()

        print("✅ [DiagnosticSDK] Floating button installed — level \(overlay.windowLevel.rawValue), "
              + "frame \(overlay.frame), scene \(String(describing: overlay.windowScene))")
    }

    private func handleSceneDisconnection(_ scene: UIWindowScene?) {
        guard let scene, window?.windowScene === scene else { return }
        teardownWindow()
        installWindowIfPossible()
    }

    private func teardownWindow() {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }

    private func restackOverlayWindow() {
        window?.stackAboveHostWindows(using: .floatingButton)
    }
}

// MARK: - Overlay window

/// Overlay window that only captures touches inside `interactiveFrame`.
final class DiagnosticFloatingButtonWindow: UIWindow, DiagnosticOverlayWindow {

    /// Frame of the button, in window coordinates. Everything outside falls through.
    var interactiveFrame: CGRect = .zero

    override var canBecomeKey: Bool {
        false
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard !isHidden, rootViewController?.view.isHidden == false, !interactiveFrame.isEmpty else { return false }
        return interactiveFrame.contains(point)
    }
}

// MARK: - Button

private final class DiagnosticFloatingButtonViewController: UIViewController, HostFollowingController {

    private enum Metrics {
        static let margin: CGFloat = 16
        static let replayIndicatorDiameterRatio: CGFloat = 0.2875
        static let replayIndicatorAnchorAngle: CGFloat = .pi / 4
        static let replayIndicatorLayerElevation: CGFloat = 1
    }

    private static let positionXDefaultsKey = "com.diagnosticsdk.floatingButton.position.x"
    private static let positionYDefaultsKey = "com.diagnosticsdk.floatingButton.position.y"
    private static let replaySessionAccessibilityValue = "Replay active"

    var onTap: (() -> Void)?
    var onHideRequest: (() -> Void)?
    var onInteractiveFrameChange: ((CGRect) -> Void)?

    private let configuration: DiagnosticConfiguration
    private let style: DiagnosticFloatingButtonStyle
    private let hidingPolicy: DiagnosticFloatingButtonHidingPolicy
    private var hasPositionedButton = false
    private var isReplaySessionRunning = false
    private var dragStartCenter: CGPoint?
    private var hostStatusBarSubscription: AnyCancellable?
    private var hostOrientationSubscription: AnyCancellable?
    private let hideTarget = DiagnosticFloatingButtonHideTargetView(frame: .zero)
    private let hideTargetFeedback = UIImpactFeedbackGenerator(style: .medium)

    private var initialPosition: CGPoint? { configuration.floatingButtonInitialPosition }
    private var persistsPosition: Bool { configuration.floatingButtonPersistsPosition }
    private var size: CGFloat { configuration.floatingButtonSize }

    private lazy var button: UIButton = {
        let size = configuration.floatingButtonSize
        let button = UIButton(type: .system)
        button.frame = CGRect(x: 0, y: 0, width: size, height: size)
        button.backgroundColor = style.backgroundColor
        button.tintColor = style.tintColor
        button.alpha = style.opacity
        button.layer.borderColor = style.borderColor?.cgColor
        button.layer.borderWidth = style.borderWidth
        button.layer.cornerRadius = size / 2
        button.layer.shadowColor = UIColor.black.cgColor
        button.layer.shadowOpacity = 0.25
        button.layer.shadowRadius = 6
        button.layer.shadowOffset = CGSize(width: 0, height: 2)
        button.layer.shadowPath = UIBezierPath(ovalIn: button.bounds).cgPath
        if !style.backgroundGradientColors.isEmpty {
            button.setBackgroundImage(makeGradientBackgroundImage(size: button.bounds.size), for: .normal)
        }
        button.setImage(Self.resolveIcon(named: style.systemImageName), for: .normal)
        button.accessibilityIdentifier = "diagnostic.floatingButton"
        button.accessibilityLabel = style.accessibilityLabel
        button.addTarget(self, action: #selector(handleTap), for: .touchUpInside)
        return button
    }()

    private func makeGradientBackgroundImage(size: CGSize) -> UIImage {
        let gradientColors = style.backgroundGradientColors.map(\.cgColor) as CFArray
        return UIGraphicsImageRenderer(size: size).image { context in
            let bounds = CGRect(origin: .zero, size: size)
            UIBezierPath(ovalIn: bounds).addClip()
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: gradientColors, locations: nil) else { return }
            context.cgContext.drawLinearGradient(
                gradient,
                start: CGPoint(x: bounds.midX, y: bounds.minY),
                end: CGPoint(x: bounds.midX, y: bounds.maxY),
                options: []
            )
        }
    }

    private lazy var replayIndicator: DiagnosticRecordingIndicatorView = {
        let radius = size / 2
        let diameter = (size * Metrics.replayIndicatorDiameterRatio).rounded()
        let anchor = CGPoint(
            x: radius + radius * cos(Metrics.replayIndicatorAnchorAngle),
            y: radius - radius * sin(Metrics.replayIndicatorAnchorAngle)
        )
        let indicator = DiagnosticRecordingIndicatorView(frame: CGRect(
            x: anchor.x - diameter / 2,
            y: anchor.y - diameter / 2,
            width: diameter,
            height: diameter
        ))
        indicator.layer.zPosition = Metrics.replayIndicatorLayerElevation
        return indicator
    }()

    private lazy var replayPulse = DiagnosticReplayPulseView(frame: CGRect(x: 0, y: 0, width: size, height: size))

    /// Falls back through a chain of symbols so an unknown name never yields an empty button.
    private static func resolveIcon(named name: String) -> UIImage? {
        let configuration = UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold)
        for candidate in [name, "ladybug.fill", "ladybug", "ant.fill", "waveform.path.ecg"] {
            if let image = UIImage(systemName: candidate, withConfiguration: configuration) {
                return image
            }
        }
        return nil
    }

    init(configuration: DiagnosticConfiguration, style: DiagnosticFloatingButtonStyle) {
        self.configuration = configuration
        self.style = style
        self.hidingPolicy = DiagnosticFloatingButtonHidingPolicy(style: style)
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

    override func loadView() {
        let container = UIView()
        container.backgroundColor = .clear
        view = container
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        hostStatusBarSubscription = followHostStatusBarUpdates()
        hostOrientationSubscription = followHostOrientationUpdates()
        view.addSubview(hideTarget)
        view.addSubview(button)
        button.insertSubview(replayPulse, at: 0)
        button.addSubview(replayIndicator)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        button.addGestureRecognizer(pan)
        refreshHideAccessibilityAction()
    }

    private func refreshHideAccessibilityAction() {
        guard canBeHiddenByDragging else {
            button.accessibilityCustomActions = nil
            return
        }
        let hint = hidingPolicy.hint(isReplaySessionRunning: isReplaySessionRunning)
        button.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "Hide. \(hint)") { [weak self] _ in
                self?.onHideRequest?()
                return true
            }
        ]
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()

        if !hasPositionedButton {
            hasPositionedButton = true
            button.center = clamp(resolveInitialCenter())
        } else {
            button.center = clamp(button.center)
        }
        layoutHideTarget()
        publishInteractiveFrame()
    }

    func setReplayIndicatorVisible(_ isVisible: Bool) {
        isReplaySessionRunning = isVisible
        replayIndicator.isActive = isVisible && style.showsReplayDot
        replayPulse.isActive = isVisible && style.pulsesWhileReplaying
        button.accessibilityValue = isVisible ? Self.replaySessionAccessibilityValue : nil
        refreshHideAccessibilityAction()
    }

    // MARK: - Interaction

    @objc private func handleTap() {
        onTap?()
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        if gesture.state == .began {
            beginDrag()
        }

        let translation = gesture.translation(in: view)
        gesture.setTranslation(.zero, in: view)

        button.center = clamp(CGPoint(x: button.center.x + translation.x,
                                      y: button.center.y + translation.y))
        publishInteractiveFrame()
        updateHideTargetHighlight()

        if gesture.state == .ended || gesture.state == .cancelled {
            endDrag()
        }
    }

    private var canBeHiddenByDragging: Bool {
        hidingPolicy.canBeHidden(isReplaySessionRunning: isReplaySessionRunning)
    }

    private func beginDrag() {
        dragStartCenter = button.center
        guard canBeHiddenByDragging else { return }
        hideTargetFeedback.prepare()
        hideTarget.setHint(hidingPolicy.hint(isReplaySessionRunning: isReplaySessionRunning))
        hideTarget.setVisible(true)
    }

    private func updateHideTargetHighlight() {
        guard canBeHiddenByDragging else { return }
        let targetCenter = hideTarget.circleCenterInSuperview
        let distance = hypot(button.center.x - targetCenter.x, button.center.y - targetCenter.y)
        let isOverTarget = distance <= hideTarget.activationRadius
        if isOverTarget && !hideTarget.isHighlighted {
            hideTargetFeedback.impactOccurred()
        }
        hideTarget.setHighlighted(isOverTarget)
    }

    private func endDrag() {
        let isDroppedOnHideTarget = canBeHiddenByDragging && hideTarget.isHighlighted
        hideTarget.setVisible(false)
        defer { dragStartCenter = nil }
        guard isDroppedOnHideTarget, let dragStartCenter else {
            storePositionIfNeeded(button.center)
            return
        }
        button.center = dragStartCenter
        publishInteractiveFrame()
        onHideRequest?()
    }

    private func layoutHideTarget() {
        let targetHeight = DiagnosticFloatingButtonHideTargetView.preferredHeight(bottomSafeAreaInset: view.safeAreaInsets.bottom)
        hideTarget.frame = CGRect(x: 0, y: view.bounds.maxY - targetHeight, width: view.bounds.width, height: targetHeight)
    }

    // MARK: - Positioning

    /// Re-publishes the touchable area, e.g. after the button was un-suspended.
    func refreshInteractiveFrame() {
        publishInteractiveFrame()
    }

    private func publishInteractiveFrame() {
        // Slightly enlarged to keep a comfortable touch target.
        onInteractiveFrameChange?(button.frame.insetBy(dx: -6, dy: -6))
    }

    private func resolveInitialCenter() -> CGPoint {
        if let initialPosition {
            return initialPosition
        }
        if persistsPosition,
           let storedX = UserDefaults.standard.object(forKey: Self.positionXDefaultsKey) as? Double,
           let storedY = UserDefaults.standard.object(forKey: Self.positionYDefaultsKey) as? Double {
            return CGPoint(x: storedX, y: storedY)
        }
        let insets = view.safeAreaInsets
        return CGPoint(
            x: view.bounds.maxX - insets.right - Metrics.margin - size / 2,
            y: view.bounds.maxY - insets.bottom - Metrics.margin * 4 - size / 2
        )
    }

    private func storePositionIfNeeded(_ center: CGPoint) {
        guard persistsPosition else { return }
        UserDefaults.standard.set(Double(center.x), forKey: Self.positionXDefaultsKey)
        UserDefaults.standard.set(Double(center.y), forKey: Self.positionYDefaultsKey)
    }

    private func clamp(_ center: CGPoint) -> CGPoint {
        let insets = view.safeAreaInsets
        let half = size / 2
        let minX = view.bounds.minX + insets.left + Metrics.margin + half
        let maxX = view.bounds.maxX - insets.right - Metrics.margin - half
        let minY = view.bounds.minY + insets.top + Metrics.margin + half
        let maxY = view.bounds.maxY - insets.bottom - Metrics.margin - half

        guard minX <= maxX, minY <= maxY else { return center }
        return CGPoint(x: min(max(center.x, minX), maxX),
                       y: min(max(center.y, minY), maxY))
    }
}
