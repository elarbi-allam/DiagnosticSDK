import UIKit

@MainActor
final class ReplaySessionRestoreScheduler {
    static let shared = ReplaySessionRestoreScheduler()

    private let restorer: ReplaySessionRestorer
    private let restorationResolver: ReplayTraceRestorationResolver
    private var applicationActivationObserver: NSObjectProtocol?
    private var isRestoringPersistedReplay = false

    private init() {
        restorer = ReplaySessionRestorer()
        restorationResolver = ReplayTraceRestorationResolver()
    }

    func restoreNowAndWhenApplicationBecomesActive() {
        restorePersistedReplay()
        guard applicationActivationObserver == nil else { return }
        applicationActivationObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.restorePersistedReplay()
            }
        }
    }

    private func restorePersistedReplay() {
        guard !isRestoringPersistedReplay, let traceFileName = restorer.pendingTraceFileName else { return }
        isRestoringPersistedReplay = true
        let restorationResolver = restorationResolver
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let restoration = restorationResolver.restoration(ofTraceFileNamed: traceFileName)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isRestoringPersistedReplay = false
                self.restorer.apply(restoration, ofTraceFileNamed: traceFileName)
            }
        }
    }
}
