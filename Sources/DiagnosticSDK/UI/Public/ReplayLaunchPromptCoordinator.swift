import SwiftUI
import UIKit

@MainActor
final class ReplayLaunchPromptCoordinator {
    static let shared = ReplayLaunchPromptCoordinator()

    private var promptWindow: ReplayLaunchPromptWindow?
    private var pendingPrompt: ReplayLaunchPromptViewModel?
    private var sceneActivationObservers: [NSObjectProtocol] = []

    private init() {}

    func present(_ prompt: ReplayLaunchPromptViewModel) {
        pendingPrompt = prompt
        if UIApplication.shared.applicationState == .active, showPendingPromptIfPossible() { return }
        observeSceneActivation()
    }

    func dismiss() {
        pendingPrompt = nil
        stopObservingSceneActivation()
        guard let promptWindow else { return }
        promptWindow.isHidden = true
        promptWindow.rootViewController = nil
        self.promptWindow = nil
        HostWindowCatalog.firstHostWindowWithRootViewController()?.makeKey()
    }

    private func showPendingPromptIfPossible() -> Bool {
        guard let pendingPrompt, promptWindow == nil else { return promptWindow != nil }
        let window: ReplayLaunchPromptWindow
        if let scene = HostWindowCatalog.foregroundWindowScene() {
            window = ReplayLaunchPromptWindow(windowScene: scene)
        } else if let hostWindow = HostWindowCatalog.firstHostWindowWithRootViewController() {
            window = ReplayLaunchPromptWindow(frame: hostWindow.frame)
        } else {
            return false
        }

        let hostingController = DiagnosticOverlayHostingController(rootView: ReplayLaunchPromptView(viewModel: pendingPrompt))
        hostingController.view.backgroundColor = .clear
        window.backgroundColor = .clear
        window.windowLevel = .alert + 2000
        window.rootViewController = hostingController
        window.makeKeyAndVisible()
        promptWindow = window
        self.pendingPrompt = nil
        stopObservingSceneActivation()
        return true
    }

    private func observeSceneActivation() {
        guard sceneActivationObservers.isEmpty else { return }
        sceneActivationObservers = [UIScene.didActivateNotification, UIApplication.didBecomeActiveNotification].map { notificationName in
            NotificationCenter.default.addObserver(forName: notificationName, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    _ = ReplayLaunchPromptCoordinator.shared.showPendingPromptIfPossible()
                }
            }
        }
    }

    private func stopObservingSceneActivation() {
        sceneActivationObservers.forEach(NotificationCenter.default.removeObserver)
        sceneActivationObservers.removeAll()
    }
}

private final class ReplayLaunchPromptWindow: UIWindow, DiagnosticOverlayWindow {}
