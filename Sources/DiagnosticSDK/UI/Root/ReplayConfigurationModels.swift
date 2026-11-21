import SwiftUI

enum ReplayRecordState: Equatable {
    case served(count: Int)
    case missed(liveInteractionID: String)
    case waiting
    case unavailable

    var symbolName: String {
        switch self {
        case .served: return ReplayLiveRequestSource.replayed.symbolName
        case .missed: return ReplayLiveRequestSource.missed.symbolName
        case .waiting: return "circle.dashed"
        case .unavailable: return "nosign"
        }
    }

    var tint: Color {
        switch self {
        case .served: return ReplayLiveRequestSource.replayed.tint
        case .missed: return ReplayLiveRequestSource.missed.tint
        case .waiting, .unavailable: return .secondary
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .served(let count): return "Served \(count) times"
        case .missed: return "Requested but not matched"
        case .waiting: return "Not requested yet"
        case .unavailable: return "Cannot be replayed"
        }
    }
}

enum ReplayRecordFilter: CaseIterable {
    case all
    case served
    case missed
    case waiting

    var symbolName: String {
        switch self {
        case .all: return "square.stack"
        case .served: return ReplayLiveRequestSource.replayed.symbolName
        case .missed: return ReplayLiveRequestSource.missed.symbolName
        case .waiting: return ReplayRecordState.waiting.symbolName
        }
    }

    var tint: Color {
        switch self {
        case .all: return .accentColor
        case .served: return ReplayLiveRequestSource.replayed.tint
        case .missed: return ReplayLiveRequestSource.missed.tint
        case .waiting: return .gray
        }
    }

    var accessibilityName: String {
        switch self {
        case .all: return "All recordings"
        case .served: return "Served"
        case .missed: return "Not matched"
        case .waiting: return "Not requested yet"
        }
    }

    func includes(_ state: ReplayRecordState) -> Bool {
        switch (self, state) {
        case (.all, _), (.served, .served), (.missed, .missed), (.waiting, .waiting), (.waiting, .unavailable):
            return true
        default:
            return false
        }
    }
}

struct ReplayRecordItem: Identifiable, Equatable {
    let id: String
    let method: String
    let hostAndPath: String
    let queryLine: String?
    let state: ReplayRecordState
    let isEnabled: Bool
    let originalInteraction: NetworkInteraction

    static func == (leftItem: ReplayRecordItem, rightItem: ReplayRecordItem) -> Bool {
        leftItem.id == rightItem.id && leftItem.state == rightItem.state && leftItem.isEnabled == rightItem.isEnabled
    }
}

struct ReplaySectionRule: Identifiable, Equatable {
    let section: ReplayMatchingSection
    let isCompared: Bool
    let ignoredFields: [ReplayIgnoredField]

    var id: ReplayMatchingSection { section }
}

extension NetworkInteraction: Identifiable {}
