import SwiftUI
import UIKit

@MainActor
final class DiagnosticExportProgressCoordinator {
    static let shared = DiagnosticExportProgressCoordinator()

    private var progressWindow: DiagnosticExportProgressWindow?
    private var runningExportCount = 0

    private init() {}

    func showingProgress<Result>(during export: () async -> Result) async -> Result {
        runningExportCount += 1
        showProgressWindowIfNeeded()
        let result = await export()
        runningExportCount -= 1
        if runningExportCount == 0 {
            hideProgressWindow()
        }
        return result
    }

    private func showProgressWindowIfNeeded() {
        guard progressWindow == nil else { return }
        let window: DiagnosticExportProgressWindow
        if let scene = HostWindowCatalog.foregroundWindowScene() {
            window = DiagnosticExportProgressWindow(windowScene: scene)
        } else if let hostWindow = HostWindowCatalog.firstHostWindowWithRootViewController() {
            window = DiagnosticExportProgressWindow(frame: hostWindow.frame)
        } else {
            return
        }
        let hostingController = DiagnosticOverlayHostingController(rootView: DiagnosticExportProgressOverlay())
        hostingController.view.backgroundColor = .clear
        window.backgroundColor = .clear
        window.windowLevel = .alert + 2000
        window.rootViewController = hostingController
        window.isHidden = false
        progressWindow = window
    }

    private func hideProgressWindow() {
        progressWindow?.isHidden = true
        progressWindow?.rootViewController = nil
        progressWindow = nil
    }
}

private final class DiagnosticExportProgressWindow: UIWindow, DiagnosticOverlayWindow {
    override var canBecomeKey: Bool {
        false
    }
}
