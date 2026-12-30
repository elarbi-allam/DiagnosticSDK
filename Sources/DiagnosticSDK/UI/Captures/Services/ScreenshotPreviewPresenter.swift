import UIKit

@MainActor
final class ScreenshotPreviewPresenter {
    private static let previewDuration: TimeInterval = 4

    private var window: DiagnosticPassthroughWindow?
    private var dismissalTask: Task<Void, Never>?

    func showCaptureFlash() {
        guard let previewController = installPreviewController() else { return }
        previewController.showCaptureFlash()
        scheduleDismissal()
    }

    func showPreview(of image: UIImage, onAction: @escaping (ScreenshotAction) -> Void) async {
        let thumbnail = await image.byPreparingThumbnail(ofSize: ScreenshotPreviewViewController.thumbnailSize(for: image))
        guard let previewController = installPreviewController() else { return }
        previewController.onAction = { [weak self] action in
            self?.dismiss()
            onAction(action)
        }
        previewController.showPreview(thumbnail ?? image)
        UIAccessibility.post(notification: .announcement, argument: "Screenshot captured")
        scheduleDismissal()
    }

    func showFailure(title: String, reason: String) {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        guard let previewController = installPreviewController() else { return }
        previewController.showFailure(title: title, reason: reason)
        UIAccessibility.post(notification: .announcement, argument: "\(title). \(reason)")
        scheduleDismissal()
    }

    private func installPreviewController() -> ScreenshotPreviewViewController? {
        if let previewController = window?.rootViewController as? ScreenshotPreviewViewController {
            return previewController
        }
        guard let windowScene = HostWindowCatalog.foregroundWindowScene() else { return nil }

        let previewWindow = DiagnosticPassthroughWindow(windowScene: windowScene)
        previewWindow.backgroundColor = .clear
        previewWindow.stackAboveHostWindows(using: .floatingButton)

        let previewController = ScreenshotPreviewViewController(
            side: ScreenshotButtonCoordinator.shared.buttonEdge == .left ? .right : .left
        )
        previewController.onInteractiveFrameChange = { [weak previewWindow] interactiveFrame in
            previewWindow?.interactiveFrame = interactiveFrame
        }
        previewController.onDismiss = { [weak self] in
            self?.dismiss()
        }
        previewController.onMenuVisibilityChange = { [weak self] isMenuVisible in
            if isMenuVisible {
                self?.dismissalTask?.cancel()
            } else {
                self?.scheduleDismissal()
            }
        }
        previewWindow.rootViewController = previewController
        previewWindow.isHidden = false
        window = previewWindow
        return previewController
    }

    private func scheduleDismissal() {
        dismissalTask?.cancel()
        guard window != nil else { return }
        dismissalTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.previewDuration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.dismiss()
        }
    }

    func dismiss() {
        dismissalTask?.cancel()
        dismissalTask = nil
        guard let dismissedWindow = window else { return }
        window = nil
        dismissedWindow.interactiveFrame = .zero
        UIView.animate(withDuration: 0.2) {
            dismissedWindow.alpha = 0
        } completion: { _ in
            dismissedWindow.isHidden = true
            dismissedWindow.rootViewController = nil
        }
    }
}
