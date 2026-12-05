import Foundation

struct ReplayRequestDescription: Equatable {
    static let wholeBodyFieldKey = "*"

    let endpoint: ReplayEndpoint
    let queryFields: [String: String]
    let headerFields: [String: String]
    let bodyFields: [String: String]?
    let bodyFingerprintSource: ReplayBodyFingerprintSource?

    func fields(in section: ReplayMatchingSection) -> [String: String]? {
        switch section {
        case .query: return queryFields
        case .headers: return headerFields
        case .body: return bodyFields
        }
    }

    static func fieldPattern(of fieldKey: String) -> String {
        guard fieldKey.contains("[") else { return fieldKey }

        var fieldPattern = ""
        var remainingKey = fieldKey[...]
        while let openingBracketIndex = remainingKey.firstIndex(of: "[") {
            fieldPattern += remainingKey[..<openingBracketIndex]
            let afterOpeningBracket = remainingKey.index(after: openingBracketIndex)
            let arrayIndexDigits = remainingKey[afterOpeningBracket...].prefix { ("0"..."9").contains($0) }
            if !arrayIndexDigits.isEmpty, remainingKey[arrayIndexDigits.endIndex...].first == "]" {
                fieldPattern += "[]"
                remainingKey = remainingKey[remainingKey.index(after: arrayIndexDigits.endIndex)...]
            } else {
                fieldPattern += "["
                remainingKey = remainingKey[afterOpeningBracket...]
            }
        }
        return fieldPattern + remainingKey
    }
}

extension ReplayRequestDescription {

    init?(liveRequest: URLRequest) {
        let capturedBody: ReplayCapturedBody
        if let httpBody = liveRequest.httpBody {
            capturedBody = .content(httpBody)
        } else {
            capturedBody = liveRequest.httpBodyStream == nil ? .absent : .unobservable
        }
        let liveBody = liveRequest.httpBody.flatMap { $0.isEmpty ? nil : $0 }
        let contentType = NetworkContentType.contentTypeHeader(in: liveRequest.allHTTPHeaderFields)
        self.init(
            url: liveRequest.url,
            method: liveRequest.httpMethod,
            headers: liveRequest.allHTTPHeaderFields,
            capturedBody: capturedBody,
            bodyFingerprintSource: { _ in liveBody.map { .body($0, contentType: contentType) } }
        )
    }

    init?(recordedRequest: RequestDetails) {
        let capturedBody: ReplayCapturedBody
        if recordedRequest.bodyOmission != nil || recordedRequest.isBodyTruncated == true {
            capturedBody = .unobservable
        } else if let bodyData = recordedRequest.bodyData, !bodyData.isEmpty {
            capturedBody = .content(bodyData)
        } else {
            capturedBody = recordedRequest.bodySizeBytes > 0 ? .unobservable : .absent
        }
        self.init(
            url: URL(string: recordedRequest.url),
            method: recordedRequest.method,
            headers: recordedRequest.headers,
            capturedBody: capturedBody,
            bodyFingerprintSource: { bodyFields in
                guard bodyFields == nil else { return nil }
                return recordedRequest.knownBodyFingerprint.map(ReplayBodyFingerprintSource.known)
            }
        )
    }

    private init?(
        url: URL?,
        method: String?,
        headers: [String: String]?,
        capturedBody: ReplayCapturedBody,
        bodyFingerprintSource: ([String: String]?) -> ReplayBodyFingerprintSource?
    ) {
        guard let url, let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }

        endpoint = ReplayEndpoint(method: method, path: components.path)
        queryFields = Self.fields(from: components.queryItems)
        headerFields = Dictionary(
            (headers ?? [:]).map { ($0.key.lowercased(), $0.value) },
            uniquingKeysWith: { firstValue, _ in firstValue }
        )
        bodyFields = ReplayBodyFieldExtractor.fields(
            of: capturedBody,
            contentType: NetworkContentType.contentTypeHeader(in: headers)
        )
        self.bodyFingerprintSource = bodyFingerprintSource(bodyFields)
    }

    fileprivate static func fields(from queryItems: [URLQueryItem]?) -> [String: String] {
        (queryItems ?? []).reduce(into: [:]) { fields, item in
            let value = item.value ?? ""
            if let existingValue = fields[item.name] {
                fields[item.name] = existingValue + "," + value
            } else {
                fields[item.name] = value
            }
        }
    }
}

extension ReplayEndpoint {
    init?(liveRequest: URLRequest) {
        guard let url = liveRequest.url,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        self.init(method: liveRequest.httpMethod, path: components.path)
    }

    init?(recordedRequest: RequestDetails) {
        guard let url = URL(string: recordedRequest.url),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        self.init(method: recordedRequest.method, path: components.path)
    }
}

extension ReplayIgnoredField {
    static func bodyField(at path: DiagnosticJSONPath, scope: ReplayRuleScope) -> ReplayIgnoredField {
        ReplayIgnoredField(
            section: .body,
            fieldPattern: ReplayRequestDescription.fieldPattern(of: path.replayFieldKey),
            scope: scope
        )
    }
}

enum ReplayBodyFingerprintSource: Equatable {
    case known(String)
    case body(Data, contentType: String?)

    var fingerprint: String {
        switch self {
        case .known(let fingerprint):
            return fingerprint
        case .body(let body, let contentType):
            return RequestBodyFingerprint.make(of: body, contentType: contentType)
        }
    }
}

enum ReplayCapturedBody {
    case absent
    case content(Data)
    case unobservable
}

enum ReplayBodyFieldExtractor {

    static func fields(of capturedBody: ReplayCapturedBody, contentType: String?) -> [String: String]? {
        switch capturedBody {
        case .absent:
            return [:]
        case .unobservable:
            return nil
        case .content(let data):
            return fields(of: data, contentType: contentType)
        }
    }

    private static func fields(of data: Data, contentType: String?) -> [String: String]? {
        switch NetworkContentType.kind(ofContentType: contentType, sniffing: data) {
        case .json:
            guard let jsonValue = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
                return wholeBodyFields(of: data)
            }
            var fields: [String: String] = [:]
            flatten(jsonValue, atPath: "", into: &fields)
            return fields
        case .formURLEncoded:
            return formFields(of: data)
        case .jsonLines, .xml, .html, .plainText:
            return wholeBodyFields(of: data)
        case .multipart, .image, .binary:
            return nil
        }
    }

    private static func formFields(of data: Data) -> [String: String]? {
        guard let body = String(data: data, encoding: .utf8) else { return nil }
        let queryItems = body.split(separator: "&").map { pair -> URLQueryItem in
            let nameAndValue = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            return URLQueryItem(
                name: FormURLEncodedComponent.decoded(nameAndValue[0]),
                value: nameAndValue.count > 1 ? FormURLEncodedComponent.decoded(nameAndValue[1]) : nil
            )
        }
        return ReplayRequestDescription.fields(from: queryItems)
    }

    private static func wholeBodyFields(of data: Data) -> [String: String]? {
        String(data: data, encoding: .utf8).map { [ReplayRequestDescription.wholeBodyFieldKey: $0] }
    }

    private static func flatten(_ jsonValue: Any, atPath path: String, into fields: inout [String: String]) {
        if let object = jsonValue as? [String: Any], !object.isEmpty {
            for (fieldName, fieldValue) in object {
                flatten(fieldValue, atPath: path.isEmpty ? fieldName : "\(path).\(fieldName)", into: &fields)
            }
        } else if let array = jsonValue as? [Any], !array.isEmpty {
            for (index, element) in array.enumerated() {
                flatten(element, atPath: "\(path)[\(index)]", into: &fields)
            }
        } else {
            fields[path.isEmpty ? ReplayRequestDescription.wholeBodyFieldKey : path] = displayValue(of: jsonValue)
        }
    }

    private static func displayValue(of jsonLeaf: Any) -> String {
        switch jsonLeaf {
        case let text as String:
            return text
        case let number as NSNumber where CFGetTypeID(number) == CFBooleanGetTypeID():
            return number.boolValue ? "true" : "false"
        case let number as NSNumber:
            return number.stringValue
        case is [String: Any]:
            return "{}"
        case is [Any]:
            return "[]"
        default:
            return "null"
        }
    }
}
