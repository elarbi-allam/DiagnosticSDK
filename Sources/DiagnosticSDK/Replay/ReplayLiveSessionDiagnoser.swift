import Foundation

struct ReplayLiveRequest {
    let interaction: NetworkInteraction
    let replayedRecordingID: String?

    var wasReplayed: Bool { replayedRecordingID != nil }
}

enum ReplayLiveRequestSource: Equatable, CaseIterable {
    case replayed
    case missed
    case resolved
    case unavailableRecording
    case network
}

struct ReplayLiveSessionDiagnosis: Equatable {
    static let empty = ReplayLiveSessionDiagnosis(
        sourcesByLiveInteractionID: [:],
        latestMissedLiveInteractionIDByRecordedID: [:],
        replayedRecordingDatesByLiveInteractionID: [:]
    )

    let sourcesByLiveInteractionID: [String: ReplayLiveRequestSource]
    let latestMissedLiveInteractionIDByRecordedID: [String: String]
    let replayedRecordingDatesByLiveInteractionID: [String: Date]

    func count(of source: ReplayLiveRequestSource) -> Int {
        sourcesByLiveInteractionID.values.filter { $0 == source }.count
    }

    func liveInteractionIDs(of source: ReplayLiveRequestSource, orderedAs orderedLiveInteractionIDs: [String]) -> [String] {
        orderedLiveInteractionIDs.filter { sourcesByLiveInteractionID[$0] == source }
    }
}

final class ReplayLiveSessionDiagnoser {
    private struct LiveRequestVerdict {
        let source: ReplayLiveRequestSource
        let closestRecordedInteractionID: String?
    }

    private struct DescribedLiveRequest {
        let description: ReplayRequestDescription?
    }

    private let matchEngine: ReplayMatchEngine
    private var describedLiveRequestsByInteractionID: [String: DescribedLiveRequest] = [:]
    private var verdictsByLiveInteractionID: [String: LiveRequestVerdict] = [:]
    private var verdictStateSignature: ReplayDiagnosisStateSignature?

    init(matchEngine: ReplayMatchEngine = .shared) {
        self.matchEngine = matchEngine
    }

    func diagnose(_ liveRequests: [ReplayLiveRequest], in state: ReplayNetworkingState) -> ReplayLiveSessionDiagnosis {
        guard state.isReplayActive, state.activeTrace != nil else { return .empty }

        let stateSignature = ReplayDiagnosisStateSignature(state: state)
        if stateSignature != verdictStateSignature {
            verdictsByLiveInteractionID = [:]
            verdictStateSignature = stateSignature
        }
        let liveInteractionIDs = Set(liveRequests.map(\.interaction.id))
        verdictsByLiveInteractionID = verdictsByLiveInteractionID.filter { liveInteractionIDs.contains($0.key) }
        describedLiveRequestsByInteractionID = describedLiveRequestsByInteractionID.filter { liveInteractionIDs.contains($0.key) }

        var sourcesByLiveInteractionID: [String: ReplayLiveRequestSource] = [:]
        var latestMissedLiveInteractionIDByRecordedID: [String: String] = [:]
        var replayedRecordingDatesByLiveInteractionID: [String: Date] = [:]

        for liveRequest in liveRequests.sorted(by: { $0.interaction.startedAt < $1.interaction.startedAt }) {
            let liveInteractionID = liveRequest.interaction.id
            let verdict = cachedVerdict(of: liveRequest, in: state)
            sourcesByLiveInteractionID[liveInteractionID] = verdict.source
            if let closestRecordedInteractionID = verdict.closestRecordedInteractionID {
                latestMissedLiveInteractionIDByRecordedID[closestRecordedInteractionID] = liveInteractionID
            }
            if let replayedRecordingID = liveRequest.replayedRecordingID,
               let replayedRecording = matchEngine.replayableCandidate(withInteractionID: replayedRecordingID, in: state) {
                replayedRecordingDatesByLiveInteractionID[liveInteractionID] = replayedRecording.interaction.startedAt
            }
        }

        return ReplayLiveSessionDiagnosis(
            sourcesByLiveInteractionID: sourcesByLiveInteractionID,
            latestMissedLiveInteractionIDByRecordedID: latestMissedLiveInteractionIDByRecordedID,
            replayedRecordingDatesByLiveInteractionID: replayedRecordingDatesByLiveInteractionID
        )
    }

    func comparisons(for liveInteraction: NetworkInteraction, in state: ReplayNetworkingState) -> [ReplayCandidateComparison] {
        guard let liveDescription = liveDescription(of: liveInteraction) else { return [] }
        return matchEngine.comparisons(for: liveDescription, in: state)
    }

    func unavailableRecordings(for liveInteraction: NetworkInteraction, in state: ReplayNetworkingState) -> [ReplayUnavailableRecording] {
        guard let liveDescription = liveDescription(of: liveInteraction) else { return [] }
        return matchEngine.unavailableRecordings(at: liveDescription.endpoint, in: state)
    }

    private func cachedVerdict(of liveRequest: ReplayLiveRequest, in state: ReplayNetworkingState) -> LiveRequestVerdict {
        let liveInteractionID = liveRequest.interaction.id
        if let cachedVerdict = verdictsByLiveInteractionID[liveInteractionID], (cachedVerdict.source == .replayed) == liveRequest.wasReplayed {
            return cachedVerdict
        }
        let verdict = verdict(of: liveRequest, in: state)
        verdictsByLiveInteractionID[liveInteractionID] = verdict
        return verdict
    }

    private func verdict(of liveRequest: ReplayLiveRequest, in state: ReplayNetworkingState) -> LiveRequestVerdict {
        guard !liveRequest.wasReplayed else {
            return LiveRequestVerdict(source: .replayed, closestRecordedInteractionID: nil)
        }
        let comparisons = comparisons(for: liveRequest.interaction, in: state)
        guard let closestComparison = comparisons.first else {
            let source: ReplayLiveRequestSource = unavailableRecordings(for: liveRequest.interaction, in: state).isEmpty ? .network : .unavailableRecording
            return LiveRequestVerdict(source: source, closestRecordedInteractionID: nil)
        }
        if comparisons.contains(where: \.isMatching) {
            return LiveRequestVerdict(source: .resolved, closestRecordedInteractionID: nil)
        }
        return LiveRequestVerdict(source: .missed, closestRecordedInteractionID: closestComparison.recordedInteraction.id)
    }

    private func liveDescription(of liveInteraction: NetworkInteraction) -> ReplayRequestDescription? {
        if let describedLiveRequest = describedLiveRequestsByInteractionID[liveInteraction.id] {
            return describedLiveRequest.description
        }
        let description = ReplayRequestDescription(recordedRequest: liveInteraction.request)
        describedLiveRequestsByInteractionID[liveInteraction.id] = DescribedLiveRequest(description: description)
        return description
    }
}

struct ReplayDiagnosisStateSignature: Equatable {
    let traceIdentity: ReplayTraceIdentity?
    let disabledInteractionIDs: Set<String>
    let matchingRules: ReplayMatchingRules

    init(state: ReplayNetworkingState) {
        traceIdentity = state.activeTrace.map(ReplayTraceIdentity.init(trace:))
        disabledInteractionIDs = state.disabledInteractionIDs
        matchingRules = state.matchingRules
    }
}
