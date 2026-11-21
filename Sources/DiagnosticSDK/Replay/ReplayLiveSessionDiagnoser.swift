import Foundation

struct ReplayLiveRequest {
    let interaction: NetworkInteraction
    let wasReplayed: Bool
}

enum ReplayLiveRequestSource: Equatable {
    case replayed
    case missed
    case resolved
    case network
}

struct ReplayLiveSessionDiagnosis: Equatable {
    static let empty = ReplayLiveSessionDiagnosis(sourcesByLiveInteractionID: [:], latestMissedLiveInteractionIDByRecordedID: [:])

    let sourcesByLiveInteractionID: [String: ReplayLiveRequestSource]
    let latestMissedLiveInteractionIDByRecordedID: [String: String]

    func count(of source: ReplayLiveRequestSource) -> Int {
        sourcesByLiveInteractionID.values.filter { $0 == source }.count
    }
}

final class ReplayLiveSessionDiagnoser {
    private let matchEngine: ReplayMatchEngine
    private var liveDescriptionsByInteractionID: [String: ReplayRequestDescription] = [:]

    init(matchEngine: ReplayMatchEngine = .shared) {
        self.matchEngine = matchEngine
    }

    func diagnose(_ liveRequests: [ReplayLiveRequest], in state: ReplayNetworkingState) -> ReplayLiveSessionDiagnosis {
        guard state.isReplayActive, state.activeTrace != nil else { return .empty }

        var sourcesByLiveInteractionID: [String: ReplayLiveRequestSource] = [:]
        var latestMissedLiveInteractionIDByRecordedID: [String: String] = [:]

        for liveRequest in liveRequests.sorted(by: { $0.interaction.startedAt < $1.interaction.startedAt }) {
            let liveInteractionID = liveRequest.interaction.id
            guard !liveRequest.wasReplayed else {
                sourcesByLiveInteractionID[liveInteractionID] = .replayed
                continue
            }

            let comparisons = comparisons(for: liveRequest.interaction, in: state)
            if comparisons.isEmpty {
                sourcesByLiveInteractionID[liveInteractionID] = .network
            } else if comparisons.contains(where: \.isMatching) {
                sourcesByLiveInteractionID[liveInteractionID] = .resolved
            } else {
                sourcesByLiveInteractionID[liveInteractionID] = .missed
                latestMissedLiveInteractionIDByRecordedID[comparisons[0].recordedInteraction.id] = liveInteractionID
            }
        }

        return ReplayLiveSessionDiagnosis(
            sourcesByLiveInteractionID: sourcesByLiveInteractionID,
            latestMissedLiveInteractionIDByRecordedID: latestMissedLiveInteractionIDByRecordedID
        )
    }

    func comparisons(for liveInteraction: NetworkInteraction, in state: ReplayNetworkingState) -> [ReplayCandidateComparison] {
        guard let liveDescription = liveDescription(of: liveInteraction) else { return [] }
        return matchEngine.comparisons(for: liveDescription, in: state)
    }

    private func liveDescription(of liveInteraction: NetworkInteraction) -> ReplayRequestDescription? {
        if let cachedDescription = liveDescriptionsByInteractionID[liveInteraction.id] {
            return cachedDescription
        }
        let description = ReplayRequestDescription(recordedRequest: liveInteraction.request)
        liveDescriptionsByInteractionID[liveInteraction.id] = description
        return description
    }
}
