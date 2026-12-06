import Foundation

enum DiagnosticFormURLEncodedTree {
    private static let unreservedCharacters = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))

    static func value(parsing text: String) -> DiagnosticJSONValue? {
        let pairs = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: "&", omittingEmptySubsequences: true)
        guard !pairs.isEmpty else { return nil }
        let members = pairs.map { pair -> DiagnosticJSONMember in
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let key = FormURLEncodedComponent.decoded(parts[0])
            let value = parts.count > 1 ? FormURLEncodedComponent.decoded(parts[1]) : ""
            return DiagnosticJSONMember(key: key, value: .string(value))
        }
        return .object(members)
    }

    static func text(of value: DiagnosticJSONValue) -> String {
        guard case .object(let members) = value else { return "" }
        return members
            .map { "\(encoded($0.key))=\(encoded(fieldText(of: $0.value)))" }
            .joined(separator: "&")
    }

    private static func fieldText(of value: DiagnosticJSONValue) -> String {
        value.editableText ?? DiagnosticJSONPrinter.compactText(of: value)
    }

    private static func encoded(_ component: String) -> String {
        component.addingPercentEncoding(withAllowedCharacters: unreservedCharacters) ?? component
    }
}
