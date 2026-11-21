import Foundation

public struct ReplayNetworkingState: Sendable {
    public let isReplayActive: Bool
    public let activeTrace: SessionTrace?
    public let disabledInteractionIDs: Set<String>
    public let matchingRules: ReplayMatchingRules

    public init(isReplayActive: Bool, activeTrace: SessionTrace?, disabledInteractionIDs: Set<String>, matchingRules: ReplayMatchingRules) {
        self.isReplayActive = isReplayActive
        self.activeTrace = activeTrace
        self.disabledInteractionIDs = disabledInteractionIDs
        self.matchingRules = matchingRules
    }

    static let inactive = ReplayNetworkingState(
        isReplayActive: false,
        activeTrace: nil,
        disabledInteractionIDs: [],
        matchingRules: .default
    )
}

enum ReplayStateMirror {
    static let current = LockedValue(ReplayNetworkingState.inactive)
}
