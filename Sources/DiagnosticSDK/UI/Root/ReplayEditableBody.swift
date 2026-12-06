import Foundation

enum ReplayStructuredBodyFormat: Equatable {
    case json
    case formURLEncoded
    case xml(declaration: String?)

    var allowsTypeChanges: Bool {
        self == .json
    }

    func storedText(of value: DiagnosticJSONValue) -> String {
        switch self {
        case .json: return DiagnosticJSONPrinter.compactText(of: value)
        case .formURLEncoded: return DiagnosticFormURLEncodedTree.text(of: value)
        case .xml(let declaration): return DiagnosticXMLTree.text(of: value, declaration: declaration)
        }
    }
}

enum ReplayEditableBody: Equatable {
    case none
    case structured(ReplayStructuredBodyFormat, DiagnosticJSONValue)
    case text(String)
    case binary

    init(storedValue: String?, encoding: CapturedBodyEncoding?, contentType: String?) {
        guard let storedValue else {
            self = .none
            return
        }
        let bodyData = encoding == .base64 ? Data(base64Encoded: storedValue) : Data(storedValue.utf8)
        guard let bodyData, let text = String(data: bodyData, encoding: .utf8) else {
            self = .binary
            return
        }
        self = Self.structuredBody(of: text, data: bodyData, contentType: contentType) ?? .text(text)
    }

    var storedText: String? {
        switch self {
        case .none, .binary: return nil
        case .structured(let format, let value): return format.storedText(of: value)
        case .text(let text): return text
        }
    }

    private static func structuredBody(of text: String, data: Data, contentType: String?) -> ReplayEditableBody? {
        switch NetworkContentType.kind(ofContentType: contentType, sniffing: data) {
        case .formURLEncoded:
            return DiagnosticFormURLEncodedTree.value(parsing: text).map { .structured(.formURLEncoded, $0) }
        case .xml:
            return DiagnosticXMLTree.value(parsing: data).map { .structured(.xml(declaration: DiagnosticXMLTree.declaration(in: text)), $0) }
        default:
            return DiagnosticJSONParser.parse(data).map { .structured(.json, $0) }
        }
    }
}

enum ReplayEditableBodyContent: Equatable {
    case none
    case structured(ReplayStructuredBodyFormat)
    case text(String)
    case binary
}
