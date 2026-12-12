import Foundation

struct ReplayFieldDifference: Identifiable, Equatable {
    let section: ReplayMatchingSection
    let fieldKey: String
    let liveValue: String?
    let recordedValue: String?
    let ignoringRule: ReplayIgnoredField?

    var id: String { "\(section.rawValue)|\(fieldKey)" }
    var fieldPattern: String { ReplayRequestDescription.fieldPattern(of: fieldKey) }
    var isIgnored: Bool { ignoringRule != nil }
}

struct ReplaySectionComparison: Identifiable, Equatable {
    let section: ReplayMatchingSection
    let isCompared: Bool
    let isComparable: Bool
    let identicalFieldCount: Int
    let differences: [ReplayFieldDifference]

    var id: ReplayMatchingSection { section }

    var blockingDifferences: [ReplayFieldDifference] {
        guard isCompared, isComparable else { return [] }
        return differences.filter { !$0.isIgnored }
    }

    var isMatching: Bool { blockingDifferences.isEmpty }
}

struct ReplayCandidateComparison: Identifiable {
    let recordedInteraction: NetworkInteraction
    let sections: [ReplaySectionComparison]

    var id: String { recordedInteraction.id }
    var isMatching: Bool { sections.allSatisfy(\.isMatching) }
    var blockingDifferences: [ReplayFieldDifference] { sections.flatMap(\.blockingDifferences) }
    var blockingDifferenceCount: Int { blockingDifferences.count }
    var comparedDifferenceCount: Int { sections.filter { $0.isCompared && $0.isComparable }.reduce(0) { $0 + $1.differences.count } }
    var resolvedDifferenceCount: Int { comparedDifferenceCount - blockingDifferenceCount }
}

enum ReplayRequestComparator {

    static func compare(
        live liveDescription: ReplayRequestDescription,
        recorded recordedDescription: ReplayRequestDescription,
        rules: ReplayMatchingRules
    ) -> [ReplaySectionComparison] {
        ReplayMatchingSection.allCases.map { section in
            compare(section, live: liveDescription, recorded: recordedDescription, rules: rules)
        }
    }

    static func matches(
        live liveDescription: ReplayRequestDescription,
        recorded recordedDescription: ReplayRequestDescription,
        rules: ReplayMatchingRules
    ) -> Bool {
        rules.comparedSections.allSatisfy { section in
            guard
                let liveFields = liveDescription.fields(in: section),
                let recordedFields = recordedDescription.fields(in: section)
            else {
                return true
            }
            return Set(liveFields.keys).union(recordedFields.keys).allSatisfy { fieldKey in
                liveFields[fieldKey] == recordedFields[fieldKey]
                    || rules.ignoredField(
                        matching: ReplayRequestDescription.fieldPattern(of: fieldKey),
                        in: section,
                        at: recordedDescription.endpoint
                    ) != nil
            }
        }
    }

    static func matchingSignature(of description: ReplayRequestDescription, rules: ReplayMatchingRules) -> [String] {
        rules.comparedSections
            .sorted { $0.rawValue < $1.rawValue }
            .flatMap { section -> [String] in
                guard let fields = description.fields(in: section) else { return ["\(section.rawValue)|?"] }
                return fields
                    .filter { fieldKey, _ in
                        rules.ignoredField(
                            matching: ReplayRequestDescription.fieldPattern(of: fieldKey),
                            in: section,
                            at: description.endpoint
                        ) == nil
                    }
                    .map { "\(section.rawValue)|\($0.key)=\($0.value)" }
                    .sorted()
            }
    }

    private static func compare(
        _ section: ReplayMatchingSection,
        live liveDescription: ReplayRequestDescription,
        recorded recordedDescription: ReplayRequestDescription,
        rules: ReplayMatchingRules
    ) -> ReplaySectionComparison {
        guard
            let liveFields = liveDescription.fields(in: section),
            let recordedFields = recordedDescription.fields(in: section)
        else {
            return ReplaySectionComparison(
                section: section,
                isCompared: rules.isCompared(section),
                isComparable: false,
                identicalFieldCount: 0,
                differences: []
            )
        }

        let fieldKeys = Set(liveFields.keys).union(recordedFields.keys)
        let differences = fieldKeys
            .filter { liveFields[$0] != recordedFields[$0] }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { fieldKey in
                ReplayFieldDifference(
                    section: section,
                    fieldKey: fieldKey,
                    liveValue: liveFields[fieldKey],
                    recordedValue: recordedFields[fieldKey],
                    ignoringRule: rules.ignoredField(
                        matching: ReplayRequestDescription.fieldPattern(of: fieldKey),
                        in: section,
                        at: recordedDescription.endpoint
                    )
                )
            }

        return ReplaySectionComparison(
            section: section,
            isCompared: rules.isCompared(section),
            isComparable: true,
            identicalFieldCount: fieldKeys.count - differences.count,
            differences: differences
        )
    }
}
