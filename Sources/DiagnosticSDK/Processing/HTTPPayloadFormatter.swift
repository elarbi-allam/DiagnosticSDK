import Foundation

enum FormattedHTTPBody {
    case empty
    case json(DiagnosticJSONDocument)
    case plain(String)
    case notCaptured(String)
}

extension FormattedHTTPBody {
    func withReplayFieldEndpoint(_ replayFieldEndpoint: ReplayEndpoint?) -> FormattedHTTPBody {
        guard case .json(let document) = self else { return self }
        return .json(document.withReplayFieldEndpoint(replayFieldEndpoint))
    }
}

enum FormattedHTTPHeaders {
    case empty
    case json(DiagnosticJSONDocument)
    case unavailable
}

enum DiagnosticJSONFormatting {
    static func prettyString(fromJSONObject jsonObject: Any) -> String? {
        guard JSONSerialization.isValidJSONObject(jsonObject),
              let prettyData = try? JSONSerialization.data(withJSONObject: jsonObject, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else {
            return nil
        }
        return String(data: prettyData, encoding: .utf8)
    }
}

enum HTTPPayloadFormatter {
    static func format(bodyData: Data?, contentType: String?) -> FormattedHTTPBody {
        guard let bodyData, !bodyData.isEmpty else { return .empty }
        let contentKind = NetworkContentType.kind(ofContentType: contentType, sniffing: bodyData)
        if contentKind == .multipart {
            return StructuredBodyFormatter.multipartSummary(from: bodyData, contentType: contentType).map(FormattedHTTPBody.plain) ?? .empty
        }
        if contentKind == .xml, let indentedXML = StructuredBodyFormatter.indentedXML(from: bodyData) {
            return .plain(indentedXML)
        }
        if let document = DiagnosticJSONDocument(jsonData: bodyData) {
            return .json(document)
        }
        let textEncoding = NetworkContentType.textEncoding(of: contentType) ?? .utf8
        guard let text = String(data: bodyData, encoding: textEncoding) ?? String(data: bodyData, encoding: .utf8) else {
            return .empty
        }
        switch contentKind {
        case .formURLEncoded:
            return .plain(StructuredBodyFormatter.formFields(from: text) ?? text)
        case .jsonLines:
            return StructuredBodyFormatter.jsonLinesArray(from: text)
                .flatMap(DiagnosticJSONDocument.init(jsonText:))
                .map(FormattedHTTPBody.json) ?? .plain(text)
        default:
            return .plain(text)
        }
    }

    static func format(text: String?) -> FormattedHTTPBody {
        guard let text, !text.isEmpty else { return .empty }
        guard let document = DiagnosticJSONDocument(jsonText: text)
                ?? Data(base64Encoded: text).flatMap(DiagnosticJSONDocument.init(jsonData:)) else { return .plain(text) }
        return .json(document)
    }

    static func format(headers: [String: String]?) -> FormattedHTTPHeaders {
        guard let headers, !headers.isEmpty else { return .empty }
        guard let document = DiagnosticJSONFormatting.prettyString(fromJSONObject: headers).flatMap(DiagnosticJSONDocument.init(jsonText:)) else {
            return .unavailable
        }
        return .json(document)
    }
}

extension FormattedHTTPBody {
    var copyableText: String? {
        switch self {
        case .json(let document): return document.prettyJSON
        case .plain(let text): return text
        case .empty, .notCaptured: return nil
        }
    }
}

extension FormattedHTTPHeaders {
    var copyableText: String? {
        guard case .json(let document) = self else { return nil }
        return document.prettyJSON
    }
}
