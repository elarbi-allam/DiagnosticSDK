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
    private let previewPresenter = ScreenshotPreviewPresenter()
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
        previewPresenter.showCaptureFlash()
        pendingSaveCount += 1
        let save = Task {
            try await library.add(image, capturedAt: capturedAt, trackedScreenName: trackedScreenName)
        }
        Task {
            await previewPresenter.showPreview(of: image) { [weak self] action in
                self?.perform(action, onScreenshotSavedBy: save)
            }
            await finish(save)
        }
    }

    func turnOff() {
        previewPresenter.dismiss()
        Task {
            do {
                try await activation.deactivate()
            } catch {
                previewPresenter.showFailure(title: "Screenshots not deleted", reason: error.localizedDescription)
            }
        }
    }

    func dismissPreview() {
        previewPresenter.dismiss()
    }

    private func finish(_ save: Task<CapturedScreenshot, Error>) async {
        do {
            _ = try await save.value
        } catch {
            previewPresenter.showFailure(title: "Screenshot not saved", reason: error.localizedDescription)
        }
        pendingSaveCount -= 1
    }

    private func perform(_ action: ScreenshotAction, onScreenshotSavedBy save: Task<CapturedScreenshot, Error>) {
        Task {
            guard let screenshot = try? await save.value else { return }
            if action == .delete {
                await delete(screenshot)
            } else {
                DiagnosticUIManager.shared.presentDashboard(
                    at: .capture(ScreenshotActionRequest(screenshotID: screenshot.id, action: action))
                )
            }
        }
    }

    private func delete(_ screenshot: CapturedScreenshot) async {
        do {
            try await library.delete([screenshot])
        } catch {
            previewPresenter.showFailure(title: "Screenshot not deleted", reason: error.localizedDescription)
        }
    }
}
