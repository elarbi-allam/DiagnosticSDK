import Combine
import UIKit

@MainActor
final class ScreenshotCaptureCoordinator: ObservableObject {
    static let shared = ScreenshotCaptureCoordinator(library: .shared, activation: .shared)

    private static let dashboardScreenName = "DiagnosticDashboard"
    private static let maximumPendingSaveCount = 2

    @Published private(set) var isBusy = false

    private let library: ScreenshotLibrary
    private let activation: ScreenshotCaptureActivation
    private let feedbackPresenter = ScreenshotFeedbackPresenter()
    private var pendingSaveCount = 0 {
        didSet { isBusy = pendingSaveCount >= Self.maximumPendingSaveCount }
    }

    private init(library: ScreenshotLibrary, activation: ScreenshotCaptureActivation) {
        self.library = library
        self.activation = activation
    }

    func captureScreenshot() {
        guard !isBusy,
              DiagnosticRuntimeState.isRunning.value,
              DiagnosticConfiguration.current.isScreenshotCaptureEnabled,
              activation.isActive,
              let image = HostScreenshotRenderer.renderForegroundScene() else { return }
        let capturedAt = Date()
        let trackedScreenName = DiagnosticUIManager.shared.isDashboardPresented
            ? Self.dashboardScreenName
            : DiagnosticContext.shared.currentScreen

        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        feedbackPresenter.showCaptureFlash()
        pendingSaveCount += 1
        Task {
            do {
                _ = try await library.add(image, capturedAt: capturedAt, trackedScreenName: trackedScreenName)
            } catch {
                feedbackPresenter.showFailure(title: "Screenshot not saved", reason: error.localizedDescription)
            }
            pendingSaveCount -= 1
        }
    }

    func turnOff() {
        Task {
            do {
                try await activation.deactivate()
            } catch {
                feedbackPresenter.showFailure(title: "Screenshots not deleted", reason: error.localizedDescription)
            }
        }
    }
}
