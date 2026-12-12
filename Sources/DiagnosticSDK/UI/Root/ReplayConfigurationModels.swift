import SwiftUI

enum ReplayRecordState: Equatable {
    case served(count: Int, latestMissedLiveInteractionID: String?)
    case missed(liveInteractionID: String)
    case waiting
    case unavailable(ReplayRecordingAvailability)

    var symbolName: String {
        switch self {
        case .served: return ReplayLiveRequestSource.replayed.symbolName
        case .missed: return ReplayLiveRequestSource.missed.symbolName
        case .waiting: return "circle.dashed"
        case .unavailable: return ReplayLiveRequestSource.unavailableRecording.symbolName
        }
    }

    var latestMissedLiveInteractionID: String? {
        switch self {
        case .served(_, let latestMissedLiveInteractionID): return latestMissedLiveInteractionID
        case .missed(let liveInteractionID): return liveInteractionID
        case .waiting, .unavailable: return nil
        }
    }

    var unavailability: ReplayRecordingAvailability? {
        if case .unavailable(let availability) = self {
            return availability
        }
        return nil
    }

    var tint: Color {
        switch self {
        case .served: return ReplayLiveRequestSource.replayed.tint
        case .missed: return ReplayLiveRequestSource.missed.tint
        case .waiting, .unavailable: return .secondary
        }
    }

    var textTint: Color {
        if case .missed = self { return .diagnosticWarningText }
        return tint
    }

    static let legendIconHelps: [ReplayIconHelp] = [
        ReplayRecordState.served(count: 1, latestMissedLiveInteractionID: nil),
        .missed(liveInteractionID: ""),
        .waiting,
        .unavailable(.noResponse)
    ].map(\.iconHelp)

    var iconHelp: ReplayIconHelp {
        switch self {
        case .served:
            return ReplayIconHelp(symbolName: symbolName, tint: tint, title: "Served", explanation: "The app received this recording. The number counts how many calls it answered.")
        case .missed:
            return ReplayIconHelp(symbolName: symbolName, tint: tint, title: "Not matched", explanation: "The app made this call but something differed, so it went to the network. Tap to see why.")
        case .waiting:
            return ReplayIconHelp(symbolName: symbolName, tint: tint, title: "Not requested yet", explanation: "The app hasn't made this call since the replay started.")
        case .unavailable:
            return ReplayIconHelp(symbolName: symbolName, tint: tint, title: "Can't be replayed", explanation: "The recording is incomplete, for example its response is missing. Record the flow again to replay it.")
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .served(let count, let latestMissedLiveInteractionID):
            let servedDescription = "Served \(count) times"
            return latestMissedLiveInteractionID == nil ? servedDescription : servedDescription + ", then requested without matching"
        case .missed: return "Requested but not matched"
        case .waiting: return "Not requested yet"
        case .unavailable(let availability): return "Cannot be replayed. \(availability.title)"
        }
    }
}

enum ReplayRecordFilter: CaseIterable {
    case all
    case served
    case missed
    case waiting
    case unavailable

    var title: String {
        switch self {
        case .all: return "All"
        case .served: return "Served"
        case .missed: return "Not matched"
        case .waiting: return "Not requested yet"
        case .unavailable: return "Can't be replayed"
        }
    }

    func includes(_ state: ReplayRecordState) -> Bool {
        switch (self, state) {
        case (.all, _), (.served, .served), (.waiting, .waiting), (.unavailable, .unavailable):
            return true
        case (.missed, _):
            return state.latestMissedLiveInteractionID != nil
        default:
            return false
        }
    }
}

struct ReplayRecordItem: Identifiable, Equatable {
    let id: String
    let displayName: String
    let endpoint: ReplayEndpoint
    let groupIndex: Int
    let isEquivalentToPreviousRecord: Bool
    let state: ReplayRecordState
    let isEnabled: Bool
    let isResponseModified: Bool
    let recordedAt: Date
    let recordedResponseStatus: Int?

    static func == (leftItem: ReplayRecordItem, rightItem: ReplayRecordItem) -> Bool {
        leftItem.id == rightItem.id
            && leftItem.displayName == rightItem.displayName
            && leftItem.isEquivalentToPreviousRecord == rightItem.isEquivalentToPreviousRecord
            && leftItem.state == rightItem.state
            && leftItem.isEnabled == rightItem.isEnabled
            && leftItem.isResponseModified == rightItem.isResponseModified
    }
}

struct ReplayRecordGroup: Identifiable, Equatable {
    let id: Int
    let endpoint: ReplayEndpoint
    let records: [ReplayRecordItem]

    static func consecutiveGroups(of records: [ReplayRecordItem]) -> [ReplayRecordGroup] {
        var groups: [ReplayRecordGroup] = []
        var currentGroupRecords: [ReplayRecordItem] = []
        for record in records {
            if let currentGroupFirstRecord = currentGroupRecords.first, currentGroupFirstRecord.groupIndex != record.groupIndex {
                groups.append(ReplayRecordGroup(id: currentGroupFirstRecord.groupIndex, endpoint: currentGroupFirstRecord.endpoint, records: currentGroupRecords))
                currentGroupRecords = []
            }
            currentGroupRecords.append(record)
        }
        if let currentGroupFirstRecord = currentGroupRecords.first {
            groups.append(ReplayRecordGroup(id: currentGroupFirstRecord.groupIndex, endpoint: currentGroupFirstRecord.endpoint, records: currentGroupRecords))
        }
        return groups
    }
}

struct ReplaySectionRule: Identifiable, Equatable {
    let section: ReplayMatchingSection
    let isCompared: Bool
    let ignoredFields: [ReplayIgnoredField]

    var id: ReplayMatchingSection { section }
}

extension NetworkInteraction: Identifiable {}
