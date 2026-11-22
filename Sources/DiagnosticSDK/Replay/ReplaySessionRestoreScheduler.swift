import UIKit

@MainActor
final class ReplaySessionRestoreScheduler {
    static let shared = ReplaySessionRestoreScheduler()

    private var applicationActivationObserver: NSObjectProtocol?

    private init() {}

    func restoreNowAndWhenApplicationBecomesActive() {
        ReplaySessionRestorer().restorePersistedReplayIfNeeded()
        guard applicationActivationObserver == nil else { return }
        applicationActivationObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                ReplaySessionRestorer().restorePersistedReplayIfNeeded()
            }
        }
    }
}
