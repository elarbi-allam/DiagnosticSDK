import Foundation

struct ReplayRoute: Hashable {
    private static let stateSafeMethods: Set<String> = ["GET", "HEAD", "OPTIONS"]

    let method: String
    let path: String

    init(method: String?, path: String) {
        self.method = (method ?? "GET")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()

        let trimmedPath = path.trimmingCharacters(in: .whitespacesAndNewlines)
        self.path = trimmedPath.isEmpty ? "/" : trimmedPath
    }

    var changesServerState: Bool {
        !Self.stateSafeMethods.contains(method)
    }
}

enum ReplayRequestDifference: Hashable {
    case queryParameter(String)
    case header(String)
    case bodyField(String)
    case body
}

struct ReplayRequestFingerprint: Hashable {
    let queryItemCounts: [ReplayQueryItem: Int]
    let comparedHeaders: [String: String]
    let body: ReplayBodyFingerprint

    func matches(_ other: ReplayRequestFingerprint) -> Bool {
        queryItemCounts == other.queryItemCounts
            && comparedHeaders == other.comparedHeaders
            && body.matches(other.body)
    }

    func differences(from other: ReplayRequestFingerprint) -> Set<ReplayRequestDifference> {
        let differingQueryParameters = Set(queryItemCounts.keys).union(other.queryItemCounts.keys)
            .filter { queryItemCounts[$0] != other.queryItemCounts[$0] }
            .map { ReplayRequestDifference.queryParameter($0.name) }

        let differingHeaders = Set(comparedHeaders.keys).union(other.comparedHeaders.keys)
            .filter { comparedHeaders[$0] != other.comparedHeaders[$0] }
            .map { ReplayRequestDifference.header($0) }

        return Set(differingQueryParameters)
            .union(differingHeaders)
            .union(body.differences(from: other.body))
    }
}

struct ReplayRequestSignature: Hashable {
    let route: ReplayRoute
    let fingerprint: ReplayRequestFingerprint
}

struct ReplayQueryItem: Hashable {
    let name: String
    let value: String?
}

enum ReplayBodyFingerprint: Hashable {
    case empty
    case content(Data)
    case notComparable

    private static let fieldPathSeparator = "."

    func matches(_ other: ReplayBodyFingerprint) -> Bool {
        if self == .notComparable || other == .notComparable {
            return true
        }
        return self == other
    }

    func differences(from other: ReplayBodyFingerprint) -> Set<ReplayRequestDifference> {
        guard !matches(other) else { return [] }
        guard
            case .content(let content) = self,
            case .content(let otherContent) = other,
            let jsonValue = try? JSONSerialization.jsonObject(with: content, options: [.fragmentsAllowed]),
            let otherJSONValue = try? JSONSerialization.jsonObject(with: otherContent, options: [.fragmentsAllowed])
        else {
            return [.body]
        }
        return Self.differences(between: jsonValue, and: otherJSONValue, atPath: [])
    }

    static func fieldPath(_ pathComponents: [String]) -> String {
        pathComponents.joined(separator: fieldPathSeparator)
    }

    private static func differences(
        between jsonValue: Any,
        and otherJSONValue: Any,
        atPath path: [String]
    ) -> Set<ReplayRequestDifference> {
        if let object = jsonValue as? [String: Any], let otherObject = otherJSONValue as? [String: Any] {
            return Set(object.keys).union(otherObject.keys).reduce(into: []) { differences, fieldName in
                let fieldPath = path + [fieldName]
                guard let fieldValue = object[fieldName], let otherFieldValue = otherObject[fieldName] else {
                    differences.insert(.bodyField(Self.fieldPath(fieldPath)))
                    return
                }
                differences.formUnion(Self.differences(between: fieldValue, and: otherFieldValue, atPath: fieldPath))
            }
        }
        if let array = jsonValue as? [Any], let otherArray = otherJSONValue as? [Any], array.count == otherArray.count {
            return zip(array, otherArray).reduce(into: []) { differences, elements in
                differences.formUnion(Self.differences(between: elements.0, and: elements.1, atPath: path))
            }
        }
        if (jsonValue as? NSObject) == (otherJSONValue as? NSObject) {
            return []
        }
        return [path.isEmpty ? .body : .bodyField(fieldPath(path))]
    }
}

struct ReplayRequestFingerprintBuilder {

    private static let contentTypeHeaderName = "content-type"

    private let ignoredQueryParameterNames: Set<String>
    private let comparedHeaderNames: Set<String>
    private let ignoredBodyFieldNames: Set<String>
    private let ignoredBodyFieldPaths: Set<String>

    init(configuration: ReplayMatchingConfiguration) {
        ignoredQueryParameterNames = configuration.ignoredQueryParameterNames
        comparedHeaderNames = Set(configuration.comparedHeaderNames.map { $0.lowercased() })
        ignoredBodyFieldNames = configuration.ignoredBodyFieldNames
        ignoredBodyFieldPaths = configuration.ignoredBodyFieldPaths
    }

    func fingerprint(ofLiveRequest request: URLRequest, queryItems: [URLQueryItem]?) -> ReplayRequestFingerprint {
        let headers = lowercasedHeaders(request.allHTTPHeaderFields)
        return ReplayRequestFingerprint(
            queryItemCounts: queryItemCounts(from: queryItems),
            comparedHeaders: comparedHeaders(in: headers),
            body: bodyFingerprint(ofLiveBody: request.httpBody, contentType: headers[Self.contentTypeHeaderName])
        )
    }

    func recordedRequestSignature(of request: RequestDetails) -> ReplayRequestSignature? {
        guard let components = URLComponents(string: request.url) else { return nil }
        return ReplayRequestSignature(
            route: ReplayRoute(method: request.method, path: components.path),
            fingerprint: fingerprint(ofRecordedRequest: request, queryItems: components.queryItems)
        )
    }

    func fingerprint(ofRecordedRequest request: RequestDetails, queryItems: [URLQueryItem]?) -> ReplayRequestFingerprint {
        ReplayRequestFingerprint(
            queryItemCounts: queryItemCounts(from: queryItems),
            comparedHeaders: comparedHeaders(in: lowercasedHeaders(request.headers)),
            body: bodyFingerprint(ofRecordedBody: request.bodyBase64)
        )
    }

    private func queryItemCounts(from queryItems: [URLQueryItem]?) -> [ReplayQueryItem: Int] {
        var counts: [ReplayQueryItem: Int] = [:]
        for item in queryItems ?? [] where !ignoredQueryParameterNames.contains(item.name) {
            counts[ReplayQueryItem(name: item.name, value: item.value), default: 0] += 1
        }
        return counts
    }

    private func lowercasedHeaders(_ headers: [String: String]?) -> [String: String] {
        Dictionary(
            (headers ?? [:]).map { ($0.key.lowercased(), $0.value) },
            uniquingKeysWith: { firstValue, _ in firstValue }
        )
    }

    private func comparedHeaders(in lowercasedHeaders: [String: String]) -> [String: String] {
        lowercasedHeaders.filter { comparedHeaderNames.contains($0.key) }
    }

    private func bodyFingerprint(ofLiveBody body: Data?, contentType: String?) -> ReplayBodyFingerprint {
        guard let body, !body.isEmpty else { return .empty }
        guard NetworkContentType.isJSON(contentType) else { return .notComparable }
        return .content(canonicalJSON(from: body) ?? body)
    }

    private func bodyFingerprint(ofRecordedBody body: String?) -> ReplayBodyFingerprint {
        guard let body, !body.isEmpty else { return .empty }
        guard !NetworkContentType.isUnsupportedBodyPlaceholder(body) else { return .notComparable }

        let textBody = Data(body.utf8)
        let canonicalBody = canonicalJSON(from: textBody)
            ?? Data(base64Encoded: body).flatMap(canonicalJSON(from:))
        return .content(canonicalBody ?? textBody)
    }

    private func canonicalJSON(from body: Data) -> Data? {
        guard let jsonValue = try? JSONSerialization.jsonObject(with: body, options: [.fragmentsAllowed]) else {
            return nil
        }
        return try? JSONSerialization.data(
            withJSONObject: removingIgnoredFields(from: jsonValue, atPath: []),
            options: [.sortedKeys, .fragmentsAllowed]
        )
    }

    private func removingIgnoredFields(from jsonValue: Any, atPath path: [String]) -> Any {
        if let object = jsonValue as? [String: Any] {
            var comparedObject: [String: Any] = [:]
            for (fieldName, fieldValue) in object {
                let fieldPath = path + [fieldName]
                guard !isIgnoredBodyField(named: fieldName, atPath: fieldPath) else { continue }
                comparedObject[fieldName] = removingIgnoredFields(from: fieldValue, atPath: fieldPath)
            }
            return comparedObject
        }
        if let array = jsonValue as? [Any] {
            return array.map { removingIgnoredFields(from: $0, atPath: path) }
        }
        return jsonValue
    }

    private func isIgnoredBodyField(named fieldName: String, atPath fieldPath: [String]) -> Bool {
        ignoredBodyFieldNames.contains(fieldName)
            || ignoredBodyFieldPaths.contains(ReplayBodyFingerprint.fieldPath(fieldPath))
    }
}
