import Foundation

public struct ReplayMatchingConfiguration: Equatable, Sendable {

    public var ignoredQueryParameterNames: Set<String>
    public var comparedHeaderNames: Set<String>
    public var ignoredBodyFieldNames: Set<String>
    public var ignoredBodyFieldPaths: Set<String>

    public init(
        ignoredQueryParameterNames: Set<String> = [],
        comparedHeaderNames: Set<String> = [],
        ignoredBodyFieldNames: Set<String> = [],
        ignoredBodyFieldPaths: Set<String> = []
    ) {
        self.ignoredQueryParameterNames = ignoredQueryParameterNames
        self.comparedHeaderNames = comparedHeaderNames
        self.ignoredBodyFieldNames = ignoredBodyFieldNames
        self.ignoredBodyFieldPaths = ignoredBodyFieldPaths
    }
}
