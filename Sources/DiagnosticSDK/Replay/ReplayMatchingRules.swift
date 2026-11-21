import Foundation

public enum ReplayMatchingSection: String, Codable, CaseIterable, Sendable {
    case query
    case headers
    case body
}

public struct ReplayEndpoint: Hashable, Codable, Sendable {
    public let method: String
    public let path: String

    public init(method: String?, path: String) {
        self.method = (method ?? "GET")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()

        let trimmedPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        self.path = trimmedPath.isEmpty ? "/" : trimmedPath
    }
}

public enum ReplayRuleScope: Hashable, Codable, Sendable {
    case everywhere
    case endpoint(ReplayEndpoint)
}

public struct ReplayIgnoredField: Hashable, Codable, Sendable {
    public let section: ReplayMatchingSection
    public let fieldPattern: String
    public let scope: ReplayRuleScope

    public init(section: ReplayMatchingSection, fieldPattern: String, scope: ReplayRuleScope) {
        self.section = section
        self.fieldPattern = section == .headers ? fieldPattern.lowercased() : fieldPattern
        self.scope = scope
    }

    func applies(to fieldPattern: String, in section: ReplayMatchingSection, at endpoint: ReplayEndpoint) -> Bool {
        guard self.section == section, self.fieldPattern == fieldPattern else { return false }
        switch scope {
        case .everywhere:
            return true
        case .endpoint(let ruleEndpoint):
            return ruleEndpoint == endpoint
        }
    }
}

public struct ReplayMatchingRules: Equatable, Codable, Sendable {
    private static let defaultIgnoredHeaderNames = [
        "authorization", "cookie", "user-agent", "date", "content-length",
        "x-request-id", "accept-language", "if-none-match", "if-modified-since"
    ]

    public static let `default` = ReplayMatchingRules(
        comparedSections: [.query, .body],
        ignoredFields: Set(defaultIgnoredHeaderNames.map {
            ReplayIgnoredField(section: .headers, fieldPattern: $0, scope: .everywhere)
        })
    )

    public var comparedSections: Set<ReplayMatchingSection>
    public var ignoredFields: Set<ReplayIgnoredField>

    public init(comparedSections: Set<ReplayMatchingSection>, ignoredFields: Set<ReplayIgnoredField>) {
        self.comparedSections = comparedSections
        self.ignoredFields = ignoredFields
    }

    func isCompared(_ section: ReplayMatchingSection) -> Bool {
        comparedSections.contains(section)
    }

    func ignoredField(
        matching fieldPattern: String,
        in section: ReplayMatchingSection,
        at endpoint: ReplayEndpoint
    ) -> ReplayIgnoredField? {
        ignoredFields
            .filter { $0.applies(to: fieldPattern, in: section, at: endpoint) }
            .min { $0.scope != .everywhere && $1.scope == .everywhere }
    }

    func ignoredFields(in section: ReplayMatchingSection) -> [ReplayIgnoredField] {
        ignoredFields
            .filter { $0.section == section }
            .sorted { $0.fieldPattern.localizedStandardCompare($1.fieldPattern) == .orderedAscending }
    }

    mutating func setSection(_ section: ReplayMatchingSection, isCompared: Bool) {
        if isCompared {
            comparedSections.insert(section)
        } else {
            comparedSections.remove(section)
        }
    }
}
