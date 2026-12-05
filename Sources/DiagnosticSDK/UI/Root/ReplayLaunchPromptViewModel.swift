import Combine
import Foundation

enum ReplayLaunchUnavailability: Equatable {
    case traceFileDeleted
    case traceFileUnreadable
    case traceFileTemporarilyUnreadable
}

enum ReplayLaunchStatus: Equatable {
    case loading
    case passwordRequired(afterRejection: Bool)
    case ready
    case unavailable(ReplayLaunchUnavailability)
}

struct ReplayLaunchReadyTrace {
    let trace: SessionTrace
    let traceFileID: String
    let password: String?
}

@MainActor
final class ReplayLaunchPromptViewModel: ObservableObject {
    let traceTitle: String
    @Published private(set) var status: ReplayLaunchStatus = .loading
    @Published private(set) var heldTaskCount = 0
    @Published var password = ""
    private(set) var readyTrace: ReplayLaunchReadyTrace?

    private let onUnlock: (String) -> Void
    private let onStartWithReplay: () -> Void
    private let onStartWithoutReplay: () -> Void
    private var heldTaskCountCancellable: AnyCancellable?

    init(
        traceTitle: String,
        heldTaskCountPublisher: AnyPublisher<Int, Never>,
        onUnlock: @escaping (String) -> Void,
        onStartWithReplay: @escaping () -> Void,
        onStartWithoutReplay: @escaping () -> Void
    ) {
        self.traceTitle = traceTitle
        self.onUnlock = onUnlock
        self.onStartWithReplay = onStartWithReplay
        self.onStartWithoutReplay = onStartWithoutReplay
        heldTaskCountCancellable = heldTaskCountPublisher.sink { [weak self] heldTaskCount in
            self?.heldTaskCount = heldTaskCount
        }
    }

    var canUnlock: Bool {
        guard case .passwordRequired = status else { return false }
        return !password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var canStartWithReplay: Bool {
        status == .ready
    }

    func unlock() {
        guard canUnlock else { return }
        onUnlock(password)
    }

    func startWithReplay() {
        guard canStartWithReplay else { return }
        onStartWithReplay()
    }

    func startWithoutReplay() {
        onStartWithoutReplay()
    }

    func showLoading() {
        status = .loading
    }

    func showReady(trace: SessionTrace, traceFileID: String, password traceFilePassword: String?) {
        readyTrace = ReplayLaunchReadyTrace(trace: trace, traceFileID: traceFileID, password: traceFilePassword)
        password = ""
        status = .ready
    }

    func showPasswordRequired(afterRejection: Bool) {
        status = .passwordRequired(afterRejection: afterRejection)
    }

    func showUnavailable(reason: ReplayLaunchUnavailability) {
        status = .unavailable(reason)
    }
}
