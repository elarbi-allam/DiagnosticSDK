import Foundation

public struct ReplayNetworkingState: Sendable {
    public let isReplayActive: Bool
    public let activeTrace: SessionTrace?
    public let disabledInteractionIDs: Set<String>
    public let queryMatchingMode: ReplayQueryMatchingMode
    public let matchingConfiguration: ReplayMatchingConfiguration
    public let traceActivationID: UUID

    public init(
        isReplayActive: Bool,
        activeTrace: SessionTrace?,
        disabledInteractionIDs: Set<String>,
        queryMatchingMode: ReplayQueryMatchingMode,
        matchingConfiguration: ReplayMatchingConfiguration = ReplayMatchingConfiguration(),
        traceActivationID: UUID = UUID()
    ) {
        self.isReplayActive = isReplayActive
        self.activeTrace = activeTrace
        self.disabledInteractionIDs = disabledInteractionIDs
        self.queryMatchingMode = queryMatchingMode
        self.matchingConfiguration = matchingConfiguration
        self.traceActivationID = traceActivationID
    }

    static let inactive = ReplayNetworkingState(
        isReplayActive: false,
        activeTrace: nil,
        disabledInteractionIDs: [],
        queryMatchingMode: .strict
    )
}

enum ReplayStateMirror {
    static let current = LockedValue(ReplayNetworkingState.inactive)
}
