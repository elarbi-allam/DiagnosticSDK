import Foundation
import Combine

@MainActor
final class ReplayActiveSessionViewModel: ObservableObject {
    @Published private(set) var isReplayRunning = false
    @Published private(set) var traceTitle: String?
    @Published private(set) var progress = ReplaySessionProgress.empty

    private let replayManager: ReplayManager
    private var stateCancellable: AnyCancellable?

    init(
        replayManager: ReplayManager = .shared,
        serveJournal: ReplayServeJournal = .shared,
        matchEngine: ReplayMatchEngine = .shared
    ) {
        self.replayManager = replayManager
        stateCancellable = Publishers.CombineLatest3(
            replayManager.replayNetworkingStatePublisher,
            serveJournal.servedCountsPublisher,
            replayManager.$activeReplayTraceFileId
        )
        .sink { [weak self] replayState, servedCountsByInteractionID, activeReplayTraceFileID in
            guard let self else { return }
            self.isReplayRunning = replayState.isReplayActive && replayState.activeTrace != nil
            self.traceTitle = ReplayManager.traceTitle(ofTraceFileID: activeReplayTraceFileID)
            self.progress = replayState.activeTrace.map { trace in
                ReplaySessionProgress(
                    replayableRecordingIDs: matchEngine.replayableCandidates(in: trace).map(\.interaction.id),
                    servedCountsByInteractionID: servedCountsByInteractionID
                )
            } ?? .empty
        }
    }

    func stopReplay() {
        replayManager.deactivate()
    }
}
