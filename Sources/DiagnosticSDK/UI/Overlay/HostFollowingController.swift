import Combine
import UIKit

#if canImport(DiagnosticSDKObjC)
import DiagnosticSDKObjC
#endif

protocol HostFollowingController: UIViewController {}

extension HostFollowingController {

    func followHostStatusBarUpdates() -> AnyCancellable {
        hostControllerNotifications(named: .DiagnosticSDKStatusBarAppearanceUpdate)
            .sink { [weak self] _ in self?.setNeedsStatusBarAppearanceUpdate() }
    }

    func followHostOrientationUpdates() -> AnyCancellable {
        hostControllerNotifications(named: .DiagnosticSDKSupportedInterfaceOrientationsMayHaveChanged)
            .merge(
                with: hostWindowNotifications(named: UIWindow.didBecomeVisibleNotification),
                hostWindowNotifications(named: UIWindow.didBecomeHiddenNotification)
            )
            .sink { [weak self] _ in
                guard #available(iOS 16.0, *) else { return }
                self?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
    }

    private func hostControllerNotifications(named notificationName: Notification.Name) -> AnyPublisher<Notification, Never> {
        NotificationCenter.default
            .publisher(for: notificationName)
            .filter { !($0.object is HostFollowingController) }
            .eraseToAnyPublisher()
    }

    private func hostWindowNotifications(named notificationName: Notification.Name) -> AnyPublisher<Notification, Never> {
        NotificationCenter.default
            .publisher(for: notificationName)
            .filter { ($0.object as? UIWindow).map(HostWindowCatalog.isHostWindow) ?? false }
            .eraseToAnyPublisher()
    }
}
