import Combine
import UIKit

@MainActor
final class ScreenshotButtonCoordinator {
    static let shared = ScreenshotButtonCoordinator(library: .shared, activation: .shared, captureCoordinator: .shared)

    private static let lateInstallationDelay: TimeInterval = 1

    private let library: ScreenshotLibrary
    private let activation: ScreenshotCaptureActivation
    private let captureCoordinator: ScreenshotCaptureCoordinator
    private var window: DiagnosticPassthroughWindow?
    private var cancellables: Set<AnyCancellable> = []
    private lazy var hostWindowStackObserver = HostWindowStackObserver { [weak self] in
        self?.window?.stackAboveHostWindows(using: .floatingButton)
    }

    private init(library: ScreenshotLibrary, activation: ScreenshotCaptureActivation, captureCoordinator: ScreenshotCaptureCoordinator) {
        self.library = library
        self.activation = activation
        self.captureCoordinator = captureCoordinator
    }

    private var buttonController: ScreenshotButtonViewController? {
        window?.rootViewController as? ScreenshotButtonViewController
    }

    var buttonEdge: DiagnosticScreenshotButtonPosition.Edge? {
        buttonController?.position.edge
    }

    func start() {
        guard cancellables.isEmpty, DiagnosticConfiguration.current.isScreenshotCaptureEnabled else { return }
        hostWindowStackObserver.start()
        observeApplicationActivation()
        observeCaptureState()
        Task { await library.refresh() }
    }

    func stop() {
        cancellables = []
        hostWindowStackObserver.stop()
        removeWindow()
    }

    private func observeApplicationActivation() {
        let notificationCenter = NotificationCenter.default
        notificationCenter.publisher(for: UIScene.didActivateNotification)
            .merge(
                with: notificationCenter.publisher(for: UIApplication.didBecomeActiveNotification),
                notificationCenter.publisher(for: UIScene.didDisconnectNotification)
            )
            .map { _ in }
            .merge(with: Just(()).delay(for: .seconds(Self.lateInstallationDelay), scheduler: DispatchQueue.main))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.refreshWindow() }
            .store(in: &cancellables)
    }

    private func observeCaptureState() {
        activation.$isActive
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshWindow() }
            .store(in: &cancellables)
        library.$screenshots
            .map(\.count)
            .removeDuplicates()
            .sink { [weak self] in self?.buttonController?.setScreenshotCount($0) }
            .store(in: &cancellables)
        captureCoordinator.$isBusy
            .removeDuplicates()
            .sink { [weak self] in self?.buttonController?.setEnabled(!$0) }
            .store(in: &cancellables)
    }

    private func refreshWindow() {
        guard activation.isActive else {
            removeWindow()
            return
        }
        if let window, isUsable(window) { return }
        removeWindow()
        installWindow()
    }

    private func isUsable(_ window: UIWindow) -> Bool {
        switch window.windowScene?.activationState {
        case .foregroundActive, .foregroundInactive: return true
        case .background: return HostWindowCatalog.foregroundWindowScene() === window.windowScene
        default: return false
        }
    }

    private func installWindow() {
        guard let windowScene = HostWindowCatalog.foregroundWindowScene() else { return }
        let buttonWindow = DiagnosticPassthroughWindow(windowScene: windowScene)
        buttonWindow.backgroundColor = .clear
        buttonWindow.stackAboveHostWindows(using: .floatingButton)

        let buttonController = ScreenshotButtonViewController(configuration: .current)
        buttonController.onInteractiveFrameChange = { [weak buttonWindow] in buttonWindow?.interactiveFrame = $0 }
        buttonController.onCapture = { [captureCoordinator] in captureCoordinator.captureScreenshot() }
        buttonController.onOpenCaptures = { DiagnosticUIManager.shared.presentDashboard(at: .captures) }
        buttonController.onTurnOff = { [captureCoordinator] in captureCoordinator.turnOff() }
        buttonController.setScreenshotCount(library.screenshots.count)
        buttonController.setEnabled(!captureCoordinator.isBusy)

        buttonWindow.rootViewController = buttonController
        buttonWindow.isHidden = false
        window = buttonWindow
    }

    private func removeWindow() {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }
}
