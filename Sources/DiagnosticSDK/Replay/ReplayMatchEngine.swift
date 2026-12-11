import Foundation

final class ReplayMatchEngine {
    static let shared = ReplayMatchEngine()

    private let cacheLock = NSLock()
    private var cachedTraceIdentity: ReplayTraceIdentity?
    private var cachedCandidates: [ReplayCandidate] = []
    private var cachedCandidatesByEndpoint: [ReplayEndpoint: [ReplayCandidate]] = [:]
    private var cachedCandidatesByInteractionID: [String: ReplayCandidate] = [:]
    private var cachedUnavailableRecordingsByEndpoint: [ReplayEndpoint: [ReplayUnavailableRecording]] = [:]
    private var preparationGeneration = 0

    func findMatch(
        for liveDescription: ReplayRequestDescription,
        in state: ReplayNetworkingState,
        servedCountsByInteractionID: [String: Int]
    ) -> NetworkInteraction? {
        guard let trace = state.activeTrace else { return nil }

        let matchingCandidates = enabledCandidates(at: liveDescription.endpoint, in: trace, state: state)
            .lazy
            .filter { ReplayRequestComparator.matches(live: liveDescription, recorded: $0.description, rules: state.matchingRules) }
        let bodyVerification = ReplayBodyVerification(live: liveDescription, rules: state.matchingRules)

        guard state.matchingRules.servesMatchesInSequence else {
            return (matchingCandidates.first(where: bodyVerification.isVerified) ?? matchingCandidates.first)?.interaction
        }
        let candidates = Array(matchingCandidates)
        let verifiedCandidates = candidates.filter(bodyVerification.isVerified)
        let matchingInteractions = (verifiedCandidates.isEmpty ? candidates : verifiedCandidates).map(\.interaction)
        return matchingInteractions.first { servedCountsByInteractionID[$0.id] == nil } ?? matchingInteractions.last
    }

    func hasEnabledCandidates(at liveEndpoint: ReplayEndpoint, in state: ReplayNetworkingState) -> Bool {
        guard let trace = state.activeTrace else { return false }
        return !enabledCandidates(at: liveEndpoint, in: trace, state: state).isEmpty
    }

    func prepareCandidatesInBackground(for trace: SessionTrace) {
        cacheLock.lock()
        let requestedGeneration = preparationGeneration
        cacheLock.unlock()
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            cacheLock.lock()
            defer { cacheLock.unlock() }
            guard preparationGeneration == requestedGeneration else { return }
            prepareCandidatesIfNeeded(for: trace)
        }
    }

    func discardPreparedCandidates() {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        preparationGeneration += 1
        cachedTraceIdentity = nil
        cachedCandidates = []
        cachedCandidatesByEndpoint = [:]
        cachedCandidatesByInteractionID = [:]
        cachedUnavailableRecordingsByEndpoint = [:]
    }

    func comparisons(
        for liveDescription: ReplayRequestDescription,
        in state: ReplayNetworkingState
    ) -> [ReplayCandidateComparison] {
        guard let trace = state.activeTrace else { return [] }

        let comparisons = enabledCandidates(at: liveDescription.endpoint, in: trace, state: state)
            .map { candidate in
                ReplayCandidateComparison(
                    recordedInteraction: candidate.interaction,
                    sections: ReplayRequestComparator.compare(
                        live: liveDescription,
                        recorded: candidate.description,
                        rules: state.matchingRules
                    )
                )
            }
        return comparisons.enumerated()
            .sorted { ($0.element.blockingDifferenceCount, $0.offset) < ($1.element.blockingDifferenceCount, $1.offset) }
            .map(\.element)
    }

    func replayableCandidates(in trace: SessionTrace) -> [ReplayCandidate] {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        prepareCandidatesIfNeeded(for: trace)
        return cachedCandidates
    }

    func replayableCandidate(withInteractionID interactionID: String, in state: ReplayNetworkingState) -> ReplayCandidate? {
        guard let trace = state.activeTrace else { return nil }
        cacheLock.lock()
        defer { cacheLock.unlock() }
        prepareCandidatesIfNeeded(for: trace)
        return cachedCandidatesByInteractionID[interactionID]
    }

    func unavailableRecordings(at liveEndpoint: ReplayEndpoint, in state: ReplayNetworkingState) -> [ReplayUnavailableRecording] {
        guard let trace = state.activeTrace else { return [] }
        cacheLock.lock()
        defer { cacheLock.unlock() }
        prepareCandidatesIfNeeded(for: trace)
        return recordedEndpoints(accepting: liveEndpoint, rules: state.matchingRules)
            .flatMap { cachedUnavailableRecordingsByEndpoint[$0] ?? [] }
            .filter { !state.disabledInteractionIDs.contains($0.interaction.id) }
    }

    private func enabledCandidates(
        at liveEndpoint: ReplayEndpoint,
        in trace: SessionTrace,
        state: ReplayNetworkingState
    ) -> [ReplayCandidate] {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        prepareCandidatesIfNeeded(for: trace)
        let acceptingEndpoints = recordedEndpoints(accepting: liveEndpoint, rules: state.matchingRules)
        let candidates = acceptingEndpoints.count == 1
            ? cachedCandidatesByEndpoint[acceptingEndpoints[0]] ?? []
            : acceptingEndpoints.flatMap { cachedCandidatesByEndpoint[$0] ?? [] }.sorted { $0.recordingOrder < $1.recordingOrder }
        return candidates.filter { !state.disabledInteractionIDs.contains($0.interaction.id) }
    }

    private func recordedEndpoints(accepting liveEndpoint: ReplayEndpoint, rules: ReplayMatchingRules) -> [ReplayEndpoint] {
        var acceptingEndpoints = rules.endpointBase(of: liveEndpoint) == nil ? [liveEndpoint] : []
        for endpointBase in rules.endpointBases where endpointBase.accepts(liveEndpoint) {
            acceptingEndpoints.append(endpointBase.endpoint)
        }
        return acceptingEndpoints
    }

    private func prepareCandidatesIfNeeded(for trace: SessionTrace) {
        let traceIdentity = ReplayTraceIdentity(trace: trace)
        guard cachedTraceIdentity != traceIdentity else { return }

        var candidates: [ReplayCandidate] = []
        var unavailableRecordingsByEndpoint: [ReplayEndpoint: [ReplayUnavailableRecording]] = [:]
        let interactions = trace.screens.flatMap(\.networkInteractions).sorted { $0.startedAt < $1.startedAt }
        for (recordingOrder, interaction) in interactions.enumerated() {
            guard let description = ReplayRequestDescription(recordedRequest: interaction.request) else { continue }
            let availability = ReplayRecordingAvailability(of: interaction)
            if availability.isReplayable {
                candidates.append(ReplayCandidate(interaction: interaction, description: description, recordingOrder: recordingOrder))
            } else {
                unavailableRecordingsByEndpoint[description.endpoint, default: []]
                    .append(ReplayUnavailableRecording(interaction: interaction, availability: availability))
            }
        }

        cachedCandidates = candidates
        cachedCandidatesByEndpoint = Dictionary(grouping: candidates, by: \.description.endpoint)
        cachedCandidatesByInteractionID = Dictionary(candidates.map { ($0.interaction.id, $0) }, uniquingKeysWith: { firstCandidate, _ in firstCandidate })
        cachedUnavailableRecordingsByEndpoint = unavailableRecordingsByEndpoint
        cachedTraceIdentity = traceIdentity
    }
}

private final class ReplayBodyVerification {
    private let liveDescription: ReplayRequestDescription
    private let comparesBody: Bool
    private lazy var liveBodyFingerprint = liveDescription.bodyFingerprintSource?.fingerprint

    init(live liveDescription: ReplayRequestDescription, rules: ReplayMatchingRules) {
        self.liveDescription = liveDescription
        comparesBody = rules.isCompared(.body)
    }

    func isVerified(_ candidate: ReplayCandidate) -> Bool {
        guard comparesBody, liveDescription.bodyFields == nil || candidate.description.bodyFields == nil else { return true }
        guard let recordedBodyFingerprint = candidate.description.bodyFingerprintSource?.fingerprint else { return false }
        return recordedBodyFingerprint == liveBodyFingerprint
    }
}

struct ReplayUnavailableRecording {
    let interaction: NetworkInteraction
    let availability: ReplayRecordingAvailability
}

struct ReplayCandidate {
    let interaction: NetworkInteraction
    let description: ReplayRequestDescription
    let recordingOrder: Int
}

struct ReplayTraceIdentity: Equatable {
    let sessionId: String
    let screenIdentities: [ObjectIdentifier]
    let interactionCount: Int

    init(trace: SessionTrace) {
        sessionId = trace.sessionId
        screenIdentities = trace.screens.map(ObjectIdentifier.init)
        interactionCount = trace.screens.reduce(0) { $0 + $1.networkInteractions.count }
    }
}
