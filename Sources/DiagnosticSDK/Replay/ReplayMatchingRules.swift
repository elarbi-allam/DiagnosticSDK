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

public struct ReplayEndpointBase: Hashable, Codable, Sendable {
    public let endpoint: ReplayEndpoint
    public let basePath: String

    public init(endpoint: ReplayEndpoint, basePath: String) {
        self.endpoint = endpoint
        self.basePath = basePath
    }

    var isValid: Bool {
        !basePath.isEmpty && endpoint.path.hasPrefix(basePath + "/") && endpoint.path.count > basePath.count + 1
    }

    var route: String {
        String(endpoint.path.dropFirst(basePath.count))
    }

    func accepts(_ liveEndpoint: ReplayEndpoint) -> Bool {
        isValid && liveEndpoint.method == endpoint.method && liveEndpoint.path.hasSuffix(route)
    }
}

public struct ReplayMatchingRules: Equatable, Codable, Sendable {
    private static let defaultIgnoredFieldPatternsBySection: [ReplayMatchingSection: [String]] = [
        .query: ["_csrf", "_dc", "cb"],
        .headers: [
            "authorization", "cookie", "user-agent", "date", "content-length", "x-request-id",
            "x-csrf-token", "accept-language", "if-none-match", "if-modified-since"
        ],
        .body: ["_csrf"]
    ]

    public static let `default` = ReplayMatchingRules(
        comparedSections: [.query, .body],
        ignoredFields: Set(defaultIgnoredFieldPatternsBySection.flatMap { section, fieldPatterns in
            fieldPatterns.map { ReplayIgnoredField(section: section, fieldPattern: $0, scope: .everywhere) }
        })
    )

    public var comparedSections: Set<ReplayMatchingSection>
    public var ignoredFields: Set<ReplayIgnoredField> {
        didSet { ignoredFieldsByPattern = Self.ignoredFieldsByPattern(of: ignoredFields) }
    }
    public private(set) var endpointBases: Set<ReplayEndpointBase>
    public var servesMatchesInSequence: Bool
    private var ignoredFieldsByPattern: [String: Set<ReplayIgnoredField>]

    public init(
        comparedSections: Set<ReplayMatchingSection>,
        ignoredFields: Set<ReplayIgnoredField>,
        endpointBases: Set<ReplayEndpointBase> = [],
        servesMatchesInSequence: Bool = false
    ) {
        self.comparedSections = comparedSections
        self.ignoredFields = ignoredFields
        self.endpointBases = endpointBases
        self.servesMatchesInSequence = servesMatchesInSequence
        self.ignoredFieldsByPattern = Self.ignoredFieldsByPattern(of: ignoredFields)
    }

    private enum CodingKeys: String, CodingKey {
        case comparedSections
        case ignoredFields
        case endpointBases
        case servesMatchesInSequence
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        comparedSections = try container.decode(Set<ReplayMatchingSection>.self, forKey: .comparedSections)
        ignoredFields = try container.decode(Set<ReplayIgnoredField>.self, forKey: .ignoredFields)
        endpointBases = (try container.decodeIfPresent(Set<ReplayEndpointBase>.self, forKey: .endpointBases) ?? []).filter(\.isValid)
        servesMatchesInSequence = try container.decodeIfPresent(Bool.self, forKey: .servesMatchesInSequence) ?? false
        ignoredFieldsByPattern = Self.ignoredFieldsByPattern(of: ignoredFields)
    }

    private static func ignoredFieldsByPattern(of ignoredFields: Set<ReplayIgnoredField>) -> [String: Set<ReplayIgnoredField>] {
        Dictionary(grouping: ignoredFields, by: \.fieldPattern).mapValues(Set.init)
    }

    func endpointBase(of endpoint: ReplayEndpoint) -> ReplayEndpointBase? {
        endpointBases.first { $0.endpoint == endpoint }
    }

    mutating func setBasePath(_ basePath: String, of endpoint: ReplayEndpoint) {
        endpointBases = endpointBases.filter { $0.endpoint != endpoint }
        let endpointBase = ReplayEndpointBase(endpoint: endpoint, basePath: basePath)
        if endpointBase.isValid {
            endpointBases.insert(endpointBase)
        }
    }

    func isCompared(_ section: ReplayMatchingSection) -> Bool {
        comparedSections.contains(section)
    }

    func ignoredField(
        matching fieldPattern: String,
        in section: ReplayMatchingSection,
        at endpoint: ReplayEndpoint
    ) -> ReplayIgnoredField? {
        ignoredFieldsByPattern[fieldPattern]?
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
