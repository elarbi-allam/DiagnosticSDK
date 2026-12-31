import UIKit

@MainActor
final class ScreenshotFeedbackPresenter {
    private static let feedbackDuration: TimeInterval = 4

    private var window: DiagnosticPassthroughWindow?
    private var dismissalTask: Task<Void, Never>?

    func showCaptureFlash() {
        UIAccessibility.post(notification: .announcement, argument: "Screenshot captured")
        guard let feedbackController = installFeedbackController() else { return }
        feedbackController.showCaptureFlash()
        scheduleDismissal()
    }

    func showFailure(title: String, reason: String) {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
        guard let feedbackController = installFeedbackController() else { return }
        feedbackController.showFailure(title: title, reason: reason)
        UIAccessibility.post(notification: .announcement, argument: "\(title). \(reason)")
        scheduleDismissal()
    }

    private func installFeedbackController() -> ScreenshotFeedbackViewController? {
        if let feedbackController = window?.rootViewController as? ScreenshotFeedbackViewController {
            return feedbackController
        }
        guard let windowScene = HostWindowCatalog.foregroundWindowScene() else { return nil }

        let feedbackWindow = DiagnosticPassthroughWindow(windowScene: windowScene)
        feedbackWindow.backgroundColor = .clear
        feedbackWindow.stackAboveHostWindows(using: .floatingButton)

        let feedbackController = ScreenshotFeedbackViewController()
        feedbackWindow.rootViewController = feedbackController
        feedbackWindow.isHidden = false
        window = feedbackWindow
        return feedbackController
    }

    private func scheduleDismissal() {
        dismissalTask?.cancel()
        dismissalTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.feedbackDuration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.dismiss()
        }
    }

    private func dismiss() {
        dismissalTask = nil
        guard let dismissedWindow = window else { return }
        window = nil
        UIView.animate(withDuration: 0.2) {
            dismissedWindow.alpha = 0
        } completion: { _ in
            dismissedWindow.isHidden = true
            dismissedWindow.rootViewController = nil
        }
    }
}
