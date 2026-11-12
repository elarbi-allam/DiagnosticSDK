import Foundation

struct ReplayRequestFingerprint {
    let queryItemCounts: [ReplayQueryItem: Int]
    let comparedHeaders: [String: String]
    let body: ReplayBodyFingerprint

    func matches(_ other: ReplayRequestFingerprint) -> Bool {
        queryItemCounts == other.queryItemCounts
            && comparedHeaders == other.comparedHeaders
            && body.matches(other.body)
    }
}

struct ReplayQueryItem: Hashable {
    let name: String
    let value: String?
}

enum ReplayBodyFingerprint: Equatable {
    case empty
    case content(Data)
    case notComparable

    func matches(_ other: ReplayBodyFingerprint) -> Bool {
        if self == .notComparable || other == .notComparable {
            return true
        }
        return self == other
    }
}

struct ReplayRequestFingerprintBuilder {

    private static let contentTypeHeaderName = "content-type"
    private static let bodyFieldPathSeparator = "."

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
            || ignoredBodyFieldPaths.contains(fieldPath.joined(separator: Self.bodyFieldPathSeparator))
    }
}
