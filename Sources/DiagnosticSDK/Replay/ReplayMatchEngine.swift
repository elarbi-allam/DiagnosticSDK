import Foundation

final class ReplayMatchEngine {
    static let shared = ReplayMatchEngine()

    private let cacheLock = NSLock()
    private let preparationLock = NSLock()
    private var cachedTraceIdentity: ReplayTraceIdentity?
    private var cachedPreparation: ReplayCandidatePreparation?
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

    @discardableResult
    func prepareCandidatesInBackground(for trace: SessionTrace) -> Task<Void, Never> {
        let requestedGeneration = currentPreparationGeneration()
        return Task.detached(priority: .userInitiated) { [self] in
            _ = preparation(for: trace, requestedAtGeneration: requestedGeneration)
        }
    }

    func discardPreparedCandidates() {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        preparationGeneration += 1
        cachedTraceIdentity = nil
        cachedPreparation = nil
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
        preparation(for: trace).candidates
    }

    func recordedDescriptionsByInteractionID(in trace: SessionTrace) -> [String: ReplayRequestDescription] {
        preparation(for: trace).descriptionsByInteractionID
    }

    func replayableCandidate(withInteractionID interactionID: String, in state: ReplayNetworkingState) -> ReplayCandidate? {
        guard let trace = state.activeTrace else { return nil }
        return preparation(for: trace).candidatesByInteractionID[interactionID]
    }

    func unavailableRecordings(at liveEndpoint: ReplayEndpoint, in state: ReplayNetworkingState) -> [ReplayUnavailableRecording] {
        guard let trace = state.activeTrace else { return [] }
        let unavailableRecordingsByEndpoint = preparation(for: trace).unavailableRecordingsByEndpoint
        return recordedEndpoints(accepting: liveEndpoint, rules: state.matchingRules)
            .flatMap { unavailableRecordingsByEndpoint[$0] ?? [] }
            .filter { !state.disabledInteractionIDs.contains($0.interaction.id) }
    }

    private func enabledCandidates(
        at liveEndpoint: ReplayEndpoint,
        in trace: SessionTrace,
        state: ReplayNetworkingState
    ) -> [ReplayCandidate] {
        let candidatesByEndpoint = preparation(for: trace).candidatesByEndpoint
        let acceptingEndpoints = recordedEndpoints(accepting: liveEndpoint, rules: state.matchingRules)
        let candidates = acceptingEndpoints.count == 1
            ? candidatesByEndpoint[acceptingEndpoints[0]] ?? []
            : acceptingEndpoints.flatMap { candidatesByEndpoint[$0] ?? [] }.sorted { $0.recordingOrder < $1.recordingOrder }
        return candidates.filter { !state.disabledInteractionIDs.contains($0.interaction.id) }
    }

    private func recordedEndpoints(accepting liveEndpoint: ReplayEndpoint, rules: ReplayMatchingRules) -> [ReplayEndpoint] {
        var acceptingEndpoints = rules.endpointBase(of: liveEndpoint) == nil ? [liveEndpoint] : []
        for endpointBase in rules.endpointBases where endpointBase.accepts(liveEndpoint) {
            acceptingEndpoints.append(endpointBase.endpoint)
        }
        return acceptingEndpoints
    }

    private func preparation(for trace: SessionTrace, requestedAtGeneration requestedGeneration: Int? = nil) -> ReplayCandidatePreparation {
        let traceIdentity = ReplayTraceIdentity(trace: trace)
        let requestedGeneration = requestedGeneration ?? currentPreparationGeneration()
        if let cachedPreparation = cachedPreparation(matching: traceIdentity) { return cachedPreparation }

        preparationLock.lock()
        defer { preparationLock.unlock() }
        if let cachedPreparation = cachedPreparation(matching: traceIdentity) { return cachedPreparation }

        let preparation = ReplayCandidatePreparation(trace: trace)
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if preparationGeneration == requestedGeneration {
            cachedTraceIdentity = traceIdentity
            cachedPreparation = preparation
        }
        return preparation
    }

    private func cachedPreparation(matching traceIdentity: ReplayTraceIdentity) -> ReplayCandidatePreparation? {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return cachedTraceIdentity == traceIdentity ? cachedPreparation : nil
    }

    private func currentPreparationGeneration() -> Int {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return preparationGeneration
    }
}

private struct ReplayCandidatePreparation {
    let candidates: [ReplayCandidate]
    let candidatesByEndpoint: [ReplayEndpoint: [ReplayCandidate]]
    let candidatesByInteractionID: [String: ReplayCandidate]
    let unavailableRecordingsByEndpoint: [ReplayEndpoint: [ReplayUnavailableRecording]]
    let descriptionsByInteractionID: [String: ReplayRequestDescription]

    init(trace: SessionTrace) {
        var candidates: [ReplayCandidate] = []
        var unavailableRecordingsByEndpoint: [ReplayEndpoint: [ReplayUnavailableRecording]] = [:]
        var descriptionsByInteractionID: [String: ReplayRequestDescription] = [:]
        let interactions = trace.screens.flatMap(\.networkInteractions).sorted { $0.startedAt < $1.startedAt }
        for (recordingOrder, interaction) in interactions.enumerated() {
            guard let description = ReplayRequestDescription(recordedRequest: interaction.request) else { continue }
            if descriptionsByInteractionID[interaction.id] == nil {
                descriptionsByInteractionID[interaction.id] = description
            }
            let availability = ReplayRecordingAvailability(of: interaction)
            if availability.isReplayable {
                candidates.append(ReplayCandidate(interaction: interaction, description: description, recordingOrder: recordingOrder))
            } else {
                unavailableRecordingsByEndpoint[description.endpoint, default: []]
                    .append(ReplayUnavailableRecording(interaction: interaction, availability: availability))
            }
        }

        self.candidates = candidates
        candidatesByEndpoint = Dictionary(grouping: candidates, by: \.description.endpoint)
        candidatesByInteractionID = Dictionary(candidates.map { ($0.interaction.id, $0) }, uniquingKeysWith: { firstCandidate, _ in firstCandidate })
        self.unavailableRecordingsByEndpoint = unavailableRecordingsByEndpoint
        self.descriptionsByInteractionID = descriptionsByInteractionID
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
