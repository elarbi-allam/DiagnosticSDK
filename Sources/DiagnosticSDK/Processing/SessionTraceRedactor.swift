import Foundation

struct SessionTraceRedactor {
    static let mask = "***"

    static let disabled = SessionTraceRedactor(redaction: .disabled, invalidatesTokenSignatures: false)

    static var sharing: SessionTraceRedactor {
        let configuration = DiagnosticConfiguration.current
        return SessionTraceRedactor(
            redaction: configuration.exportRedaction,
            invalidatesTokenSignatures: configuration.invalidatesTokensWhenSharing
        )
    }

    private static let urlHeaderNames: Set<String> = ["location", "contentlocation", "referer"]

    let isEnabled: Bool
    private let invalidatesTokenSignatures: Bool
    private let headerNames: Set<String>
    private let queryParameterNames: Set<String>
    private let bodyFieldNames: Set<String>

    init(redaction: DiagnosticExportRedaction, invalidatesTokenSignatures: Bool) {
        isEnabled = redaction.isEnabled || invalidatesTokenSignatures
        self.invalidatesTokenSignatures = invalidatesTokenSignatures
        headerNames = Set(redaction.headerNames.map(Self.comparableName))
        queryParameterNames = Set(redaction.queryParameterNames.map(Self.comparableName))
        bodyFieldNames = Set(redaction.bodyFieldNames.map(Self.comparableName))
    }

    func redacting(_ session: SessionTrace) -> SessionTrace {
        guard isEnabled else { return session }
        var redactedSession = session
        redactedSession.screens = session.screens.map { screen in
            ScreenNode(copying: screen, networkInteractions: screen.networkInteractions.map(redacting))
        }
        return redactedSession
    }

    func redacting(_ interaction: NetworkInteraction) -> NetworkInteraction {
        guard isEnabled else { return interaction }
        return interaction.replacing(request: redacting(interaction.request), response: interaction.response.map(redacting))
    }

    private func redacting(_ request: RequestDetails) -> RequestDetails {
        RequestDetails(
            url: redactingURL(request.url),
            method: request.method,
            headers: redacting(request.headers),
            bodyBase64: redactingBody(request.bodyBase64, encoding: request.bodyEncoding ?? .text, headers: request.headers),
            bodySizeBytes: request.bodySizeBytes,
            bodyEncoding: request.bodyEncoding,
            bodyCaptureLimitBytes: request.bodyCaptureLimitBytes,
            bodyOmission: request.bodyOmission,
            bodyFingerprint: request.bodyFingerprint
        )
    }

    private func redacting(_ response: ResponseDetails) -> ResponseDetails {
        ResponseDetails(
            status: response.status,
            headers: redacting(response.headers),
            bodyBase64: redactingBody(response.bodyBase64, encoding: response.bodyEncoding ?? .text, headers: response.headers),
            bodySizeBytes: response.bodySizeBytes,
            errorDescription: response.errorDescription.map(invalidatingTokenSignatures),
            bodyEncoding: response.bodyEncoding,
            bodyCaptureLimitBytes: response.bodyCaptureLimitBytes,
            bodyOmission: response.bodyOmission,
            networkError: response.networkError,
            finalURL: response.finalURL.map(redactingURL)
        )
    }

    func redactingURL(_ url: String) -> String {
        invalidatingTokenSignatures(in: redactingQuery(of: url))
    }

    private func redacting(_ headers: [String: String]?) -> [String: String]? {
        headers.map { headers in
            headers.reduce(into: [:]) { redactedHeaders, header in
                redactedHeaders[header.key] = redactingHeaderValue(header.value, named: Self.comparableName(header.key))
            }
        }
    }

    private func redactingHeaderValue(_ value: String, named comparableName: String) -> String {
        guard !headerNames.contains(comparableName) else { return Self.mask }
        return Self.urlHeaderNames.contains(comparableName) ? redactingURL(value) : invalidatingTokenSignatures(in: value)
    }

    private func redactingQuery(of url: String) -> String {
        guard var components = URLComponents(string: url),
              let queryItems = components.percentEncodedQueryItems,
              queryItems.contains(where: isSensitiveQueryItem) else { return url }
        components.percentEncodedQueryItems = queryItems.map { queryItem in
            isSensitiveQueryItem(queryItem) ? URLQueryItem(name: queryItem.name, value: Self.mask) : queryItem
        }
        return components.string ?? url
    }

    private func isSensitiveQueryItem(_ queryItem: URLQueryItem) -> Bool {
        queryItem.value != nil
            && queryParameterNames.contains(Self.comparableName(queryItem.name.removingPercentEncoding ?? queryItem.name))
    }

    private func redactingBody(_ storedValue: String?, encoding: CapturedBodyEncoding?, headers: [String: String]?) -> String? {
        guard let storedValue, !storedValue.isEmpty else { return storedValue }
        switch encoding {
        case .text:
            return invalidatingTokenSignatures(in: redactingFields(of: storedValue, headers: headers))
        case .base64:
            return redactingBase64Body(storedValue)
        case nil:
            return storedValue
        }
    }

    private func redactingBase64Body(_ encodedBody: String) -> String {
        guard let bodyData = Data(base64Encoded: encodedBody),
              let bodyText = String(data: bodyData, encoding: .isoLatin1) else { return encodedBody }
        let invalidatedText = invalidatingTokenSignatures(in: bodyText)
        guard invalidatedText != bodyText else { return encodedBody }
        return invalidatedText.data(using: .isoLatin1)?.base64EncodedString() ?? encodedBody
    }

    private func redactingFields(of body: String, headers: [String: String]?) -> String {
        guard !bodyFieldNames.isEmpty else { return body }
        let contentType = NetworkContentType.contentTypeHeader(in: headers)
        switch NetworkContentType.kind(ofContentType: contentType, sniffing: Data(body.utf8)) {
        case .json:
            return redactingJSONBody(body)
        case .jsonLines:
            return redactingJSONLinesBody(body)
        case .formURLEncoded:
            return redactingFormBody(body)
        case .xml, .html, .plainText, .multipart, .image, .binary:
            return body
        }
    }

    func invalidatingTokenSignatures(in text: String) -> String {
        invalidatesTokenSignatures ? SignedTokenInvalidator.invalidatingSignatures(in: text) : text
    }

    private func redactingJSONBody(_ body: String) -> String {
        guard let jsonValue = DiagnosticJSONParser.parse(Data(body.utf8)) else { return Self.mask }
        let redactedValue = redacting(jsonValue)
        return redactedValue == jsonValue ? body : DiagnosticJSONPrinter.compactText(of: redactedValue)
    }

    private func redactingJSONLinesBody(_ body: String) -> String {
        body
            .components(separatedBy: "\n")
            .map { line in
                line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? line : redactingJSONBody(line)
            }
            .joined(separator: "\n")
    }

    private func redacting(_ jsonValue: DiagnosticJSONValue) -> DiagnosticJSONValue {
        switch jsonValue {
        case .object(let members):
            return .object(members.map { member in
                let isSensitive = bodyFieldNames.contains(Self.comparableName(member.key)) && member.value != .null
                return DiagnosticJSONMember(key: member.key, value: isSensitive ? .string(Self.mask) : redacting(member.value))
            })
        case .array(let elements):
            return .array(elements.map(redacting))
        case .string, .number, .bool, .null:
            return jsonValue
        }
    }

    private func redactingFormBody(_ body: String) -> String {
        body
            .split(separator: "&", omittingEmptySubsequences: false)
            .map { field -> String in
                let nameAndValue = field.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                guard nameAndValue.count == 2,
                      bodyFieldNames.contains(Self.comparableName(FormURLEncodedComponent.decoded(nameAndValue[0]))) else {
                    return String(field)
                }
                return "\(nameAndValue[0])=\(Self.mask)"
            }
            .joined(separator: "&")
    }

    private static func comparableName(_ name: String) -> String {
        name.lowercased().filter { $0 != "_" && $0 != "-" }
    }
}
