import Foundation

public final class ReplayMatchEngine {
    private let lock = NSLock()
    private var preparedReplay: PreparedReplay?

    public init() {}

    public func containsMatch(for liveRequest: URLRequest, in state: ReplayNetworkingState) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard let preparedReplay = preparedReplay(for: state) else { return false }
        return !matchingInteractions(for: liveRequest, in: preparedReplay, state: state).isEmpty
    }

    public func consumeMatch(for liveRequest: URLRequest, in state: ReplayNetworkingState) -> NetworkInteraction? {
        lock.lock()
        defer { lock.unlock() }

        guard var preparedReplay = preparedReplay(for: state) else { return nil }

        let matchingInteractions = matchingInteractions(for: liveRequest, in: preparedReplay, state: state)
        let stateChangePositions = preparedReplay.stateChangingInteractions
            .filter { !state.disabledInteractionIDs.contains($0.interaction.id) }
            .map(\.timelinePosition)

        guard
            let servedPosition = preparedReplay.cursor.nextPosition(
                amongCandidatePositions: matchingInteractions.map(\.timelinePosition),
                stateChangePositions: stateChangePositions
            ),
            let servedInteraction = matchingInteractions.first(where: { $0.timelinePosition == servedPosition })
        else {
            return nil
        }

        preparedReplay.cursor.markServed(
            position: servedPosition,
            changesServerState: servedInteraction.changesServerState
        )
        self.preparedReplay = preparedReplay
        return servedInteraction.interaction
    }

    private func matchingInteractions(
        for liveRequest: URLRequest,
        in preparedReplay: PreparedReplay,
        state: ReplayNetworkingState
    ) -> [PreparedInteraction] {
        guard
            let liveURL = liveRequest.url,
            let liveComponents = URLComponents(url: liveURL, resolvingAgainstBaseURL: false)
        else {
            return []
        }

        let liveRouteKey = ReplayRouteKey(method: liveRequest.httpMethod, path: liveComponents.path)
        let enabledInteractions = (preparedReplay.interactionsByRoute[liveRouteKey] ?? [])
            .filter { !state.disabledInteractionIDs.contains($0.interaction.id) }

        guard !enabledInteractions.isEmpty else { return [] }

        switch state.queryMatchingMode {
        case .ignore:
            return enabledInteractions
        case .strict:
            let liveFingerprint = preparedReplay.fingerprintBuilder.fingerprint(
                ofLiveRequest: liveRequest,
                queryItems: liveComponents.queryItems
            )
            return enabledInteractions.filter { $0.fingerprint.matches(liveFingerprint) }
        }
    }

    private func preparedReplay(for state: ReplayNetworkingState) -> PreparedReplay? {
        guard let trace = state.activeTrace else { return nil }

        let preparationKey = ReplayPreparationKey(
            traceActivationID: state.traceActivationID,
            matchingConfiguration: state.matchingConfiguration
        )
        if let preparedReplay, preparedReplay.key == preparationKey {
            return preparedReplay
        }

        let freshlyPreparedReplay = PreparedReplay(key: preparationKey, trace: trace)
        preparedReplay = freshlyPreparedReplay
        return freshlyPreparedReplay
    }
}

private struct ReplayPreparationKey: Equatable {
    let traceActivationID: UUID
    let matchingConfiguration: ReplayMatchingConfiguration
}

private struct PreparedReplay {
    let key: ReplayPreparationKey
    let fingerprintBuilder: ReplayRequestFingerprintBuilder
    let interactionsByRoute: [ReplayRouteKey: [PreparedInteraction]]
    let stateChangingInteractions: [PreparedInteraction]
    var cursor = ReplayTimelineCursor()

    init(key: ReplayPreparationKey, trace: SessionTrace) {
        let fingerprintBuilder = ReplayRequestFingerprintBuilder(configuration: key.matchingConfiguration)
        let preparedInteractions = Self.chronologicalInteractions(of: trace)
            .enumerated()
            .compactMap { timelinePosition, interaction in
                PreparedInteraction(
                    interaction: interaction,
                    timelinePosition: timelinePosition,
                    fingerprintBuilder: fingerprintBuilder
                )
            }

        self.key = key
        self.fingerprintBuilder = fingerprintBuilder
        self.interactionsByRoute = Dictionary(grouping: preparedInteractions, by: \.routeKey)
        self.stateChangingInteractions = preparedInteractions.filter(\.changesServerState)
    }

    private static func chronologicalInteractions(of trace: SessionTrace) -> [NetworkInteraction] {
        trace.screens
            .flatMap(\.networkInteractions)
            .enumerated()
            .sorted { ($0.element.startedAt, $0.offset) < ($1.element.startedAt, $1.offset) }
            .map(\.element)
    }
}

private struct PreparedInteraction {
    let interaction: NetworkInteraction
    let timelinePosition: Int
    let routeKey: ReplayRouteKey
    let changesServerState: Bool
    let fingerprint: ReplayRequestFingerprint

    init?(
        interaction: NetworkInteraction,
        timelinePosition: Int,
        fingerprintBuilder: ReplayRequestFingerprintBuilder
    ) {
        guard
            let components = URLComponents(string: interaction.request.url),
            Self.storedResponseAllowsJSONMocking(interaction)
        else {
            return nil
        }

        let routeKey = ReplayRouteKey(method: interaction.request.method, path: components.path)

        self.interaction = interaction
        self.timelinePosition = timelinePosition
        self.routeKey = routeKey
        self.changesServerState = routeKey.changesServerState
        self.fingerprint = fingerprintBuilder.fingerprint(
            ofRecordedRequest: interaction.request,
            queryItems: components.queryItems
        )
    }

    private static func storedResponseAllowsJSONMocking(_ interaction: NetworkInteraction) -> Bool {
        guard let headers = interaction.response?.headers, !headers.isEmpty else {
            return false
        }

        guard let rawContentType = headers.first(where: { key, _ in
            key.caseInsensitiveCompare("Content-Type") == .orderedSame
        })?.value else {
            return false
        }

        let primaryMediaType = rawContentType
            .split(separator: ";", maxSplits: 1, omittingEmptySubsequences: true)
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""

        if primaryMediaType.isEmpty {
            return false
        }

        return primaryMediaType.contains("json")
    }
}

private struct ReplayRouteKey: Hashable {
    private static let stateSafeMethods: Set<String> = ["GET", "HEAD", "OPTIONS"]

    let method: String
    let path: String

    init(method: String?, path: String) {
        self.method = (method ?? "GET")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()

        let trimmedPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        self.path = trimmedPath.isEmpty ? "/" : trimmedPath
    }

    var changesServerState: Bool {
        !Self.stateSafeMethods.contains(method)
    }
}
