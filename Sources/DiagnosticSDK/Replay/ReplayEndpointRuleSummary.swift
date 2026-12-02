import Foundation

enum ReplayFieldRuleState: Equatable {
    case compared
    case ignoredEverywhere
    case ignoredAtEndpoint
}

struct ReplayEndpointFieldRule: Identifiable, Equatable {
    let fieldPattern: String
    let sampleValue: String?
    let state: ReplayFieldRuleState

    var id: String { fieldPattern }
}

enum ReplayEndpointSectionAvailability: Equatable {
    case compared
    case notCompared
    case notComparable
}

struct ReplayEndpointSectionRules: Identifiable, Equatable {
    let section: ReplayMatchingSection
    let availability: ReplayEndpointSectionAvailability
    let fieldRules: [ReplayEndpointFieldRule]

    var id: ReplayMatchingSection { section }
}

struct ReplayEndpointRuleGroup: Identifiable, Equatable {
    let endpoint: ReplayEndpoint
    let ignoredFieldCount: Int
    let hasCustomBase: Bool

    var id: ReplayEndpoint { endpoint }
}

enum ReplayEndpointRuleSummary {
    static func sections(
        at endpoint: ReplayEndpoint,
        recordedDescription: ReplayRequestDescription?,
        rules: ReplayMatchingRules
    ) -> [ReplayEndpointSectionRules] {
        ReplayMatchingSection.allCases.map { section in
            let recordedFields = recordedDescription.map { $0.fields(in: section) } ?? [:]
            return ReplayEndpointSectionRules(
                section: section,
                availability: availability(of: section, recordedFields: recordedFields, rules: rules),
                fieldRules: fieldRules(in: section, at: endpoint, recordedFields: recordedFields ?? [:], rules: rules)
            )
        }
    }

    static func groups(of rules: ReplayMatchingRules) -> [ReplayEndpointRuleGroup] {
        let ignoredFieldCountsByEndpoint = rules.ignoredFields.reduce(into: [ReplayEndpoint: Int]()) { counts, ignoredField in
            if case .endpoint(let endpoint) = ignoredField.scope {
                counts[endpoint, default: 0] += 1
            }
        }
        let customBaseEndpoints = Set(rules.endpointBases.map(\.endpoint))
        return customBaseEndpoints.union(ignoredFieldCountsByEndpoint.keys)
            .map { endpoint in
                ReplayEndpointRuleGroup(
                    endpoint: endpoint,
                    ignoredFieldCount: ignoredFieldCountsByEndpoint[endpoint] ?? 0,
                    hasCustomBase: customBaseEndpoints.contains(endpoint)
                )
            }
            .sorted { ($0.endpoint.path, $0.endpoint.method) < ($1.endpoint.path, $1.endpoint.method) }
    }

    private static func availability(
        of section: ReplayMatchingSection,
        recordedFields: [String: String]?,
        rules: ReplayMatchingRules
    ) -> ReplayEndpointSectionAvailability {
        guard rules.isCompared(section) else { return .notCompared }
        return recordedFields == nil ? .notComparable : .compared
    }

    private static func fieldRules(
        in section: ReplayMatchingSection,
        at endpoint: ReplayEndpoint,
        recordedFields: [String: String],
        rules: ReplayMatchingRules
    ) -> [ReplayEndpointFieldRule] {
        var sampleValuesByPattern: [String: String] = [:]
        for (fieldKey, fieldValue) in recordedFields.sorted(by: { $0.key < $1.key }) {
            let fieldPattern = ReplayRequestDescription.fieldPattern(of: fieldKey)
            if sampleValuesByPattern[fieldPattern] == nil {
                sampleValuesByPattern[fieldPattern] = fieldValue
            }
        }
        let endpointIgnoredPatterns = Set(rules.ignoredFields.compactMap { ignoredField -> String? in
            guard ignoredField.section == section, ignoredField.scope == .endpoint(endpoint) else { return nil }
            return ignoredField.fieldPattern
        })

        return Set(sampleValuesByPattern.keys).union(endpointIgnoredPatterns)
            .map { fieldPattern in
                ReplayEndpointFieldRule(
                    fieldPattern: fieldPattern,
                    sampleValue: sampleValuesByPattern[fieldPattern],
                    state: state(of: fieldPattern, in: section, at: endpoint, endpointIgnoredPatterns: endpointIgnoredPatterns, rules: rules)
                )
            }
            .sorted { $0.fieldPattern.localizedStandardCompare($1.fieldPattern) == .orderedAscending }
    }

    private static func state(
        of fieldPattern: String,
        in section: ReplayMatchingSection,
        at endpoint: ReplayEndpoint,
        endpointIgnoredPatterns: Set<String>,
        rules: ReplayMatchingRules
    ) -> ReplayFieldRuleState {
        if endpointIgnoredPatterns.contains(fieldPattern) {
            return .ignoredAtEndpoint
        }
        let everywhereRule = ReplayIgnoredField(section: section, fieldPattern: fieldPattern, scope: .everywhere)
        return rules.ignoredFields.contains(everywhereRule) ? .ignoredEverywhere : .compared
    }
}
