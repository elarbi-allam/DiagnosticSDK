import Foundation

final class ReplayMatchEngine {
    static let shared = ReplayMatchEngine()

    private let cacheLock = NSLock()
    private var cachedTraceKey: TraceCacheKey?
    private var cachedCandidates: [ReplayCandidate] = []
    private var cachedCandidatesByEndpoint: [ReplayEndpoint: [ReplayCandidate]] = [:]

    func findMatch(
        for liveDescription: ReplayRequestDescription,
        in state: ReplayNetworkingState,
        servedCountsByInteractionID: [String: Int]
    ) -> NetworkInteraction? {
        guard let trace = state.activeTrace else { return nil }

        let matchingInteractions = enabledCandidates(at: liveDescription.endpoint, in: trace, state: state)
            .filter { ReplayRequestComparator.matches(live: liveDescription, recorded: $0.description, rules: state.matchingRules) }
            .map(\.interaction)

        return matchingInteractions.first { servedCountsByInteractionID[$0.id] == nil } ?? matchingInteractions.last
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

    private func enabledCandidates(
        at endpoint: ReplayEndpoint,
        in trace: SessionTrace,
        state: ReplayNetworkingState
    ) -> [ReplayCandidate] {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        prepareCandidatesIfNeeded(for: trace)
        return (cachedCandidatesByEndpoint[endpoint] ?? [])
            .filter { !state.disabledInteractionIDs.contains($0.interaction.id) }
    }

    private func prepareCandidatesIfNeeded(for trace: SessionTrace) {
        let traceKey = TraceCacheKey(trace: trace)
        guard cachedTraceKey != traceKey else { return }

        cachedCandidates = trace.screens
            .flatMap(\.networkInteractions)
            .sorted { $0.startedAt < $1.startedAt }
            .compactMap { interaction in
                guard
                    ReplayResponseFactory.canReplay(interaction),
                    let description = ReplayRequestDescription(recordedRequest: interaction.request)
                else {
                    return nil
                }
                return ReplayCandidate(interaction: interaction, description: description)
            }
        cachedCandidatesByEndpoint = Dictionary(grouping: cachedCandidates, by: \.description.endpoint)
        cachedTraceKey = traceKey
    }
}

struct ReplayCandidate {
    let interaction: NetworkInteraction
    let description: ReplayRequestDescription
}

private struct TraceCacheKey: Equatable {
    let sessionId: String
    let screenCount: Int
    let interactionCount: Int

    init(trace: SessionTrace) {
        sessionId = trace.sessionId
        screenCount = trace.screens.count
        interactionCount = trace.screens.reduce(0) { $0 + $1.networkInteractions.count }
    }
}
