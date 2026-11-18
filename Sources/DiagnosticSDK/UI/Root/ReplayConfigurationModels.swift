import SwiftUI
import Combine

enum ReplayDisplayMode {
    case timeline
    case grouped
}

enum ReplayInteractionGroupingKey: Hashable {
    case route(ReplayRoute)
    case signature(ReplayRequestSignature)
    case unparsableRequest(interactionID: String)
}

struct ReplayInteractionGroup: Identifiable, Equatable {
    let id: ReplayInteractionGroupingKey
    let path: String
    let interactions: [ReplayInteractionItem]
}

struct ReplayInteractionItem: Identifiable, Equatable {
    let id: String
    let startedAt: Date
    let method: String
    let hostAndPath: String
    let path: String
    let groupingKey: ReplayInteractionGroupingKey
    let queryDisplayLine: String?
    let bodyDisplayLine: String?
    let originalInteraction: NetworkInteraction

    static func == (leftItem: ReplayInteractionItem, rightItem: ReplayInteractionItem) -> Bool {
        leftItem.id == rightItem.id && leftItem.groupingKey == rightItem.groupingKey
    }
}

struct ReplayUnmatchedRequestItem: Identifiable, Equatable {
    let id: String
    let method: String
    let path: String
    let differenceLabels: [String]
    let occurrenceCount: Int
    let lastOccurredAt: Date
    let closestRecordedInteraction: NetworkInteraction?

    static func == (leftItem: ReplayUnmatchedRequestItem, rightItem: ReplayUnmatchedRequestItem) -> Bool {
        leftItem.id == rightItem.id
            && leftItem.occurrenceCount == rightItem.occurrenceCount
            && leftItem.lastOccurredAt == rightItem.lastOccurredAt
    }
}

struct ReplayMatchingRuleSummary: Identifiable, Equatable {
    let title: String
    let fieldNames: [String]

    var id: String { title }
}

extension NetworkInteraction: Identifiable {}
