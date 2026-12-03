import Foundation

enum DiagnosticJSONTokenKind {
    case key
    case string
    case number
    case literal
    case punctuation
}

struct DiagnosticJSONToken {
    let text: String
    let kind: DiagnosticJSONTokenKind
}

struct DiagnosticJSONLine {
    let depth: Int
    let tokens: [DiagnosticJSONToken]

    var text: String {
        tokens.map(\.text).joined()
    }
}

enum DiagnosticJSONPrinter {
    static let indentationUnit = "  "

    static func lines(of value: DiagnosticJSONValue) -> [DiagnosticJSONLine] {
        var lines: [DiagnosticJSONLine] = []
        appendLines(of: value, key: nil, depth: 0, isLast: true, to: &lines)
        return lines
    }

    static func prettyText(of lines: [DiagnosticJSONLine]) -> String {
        lines
            .map { String(repeating: indentationUnit, count: $0.depth) + $0.text }
            .joined(separator: "\n")
    }

    static func copyableText(of value: DiagnosticJSONValue) -> String {
        switch value {
        case .string(let text): return text
        case .number(let number): return number
        case .bool(let flag): return flag ? "true" : "false"
        case .null: return "null"
        case .object, .array: return prettyText(of: lines(of: value))
        }
    }

    static func compactText(of value: DiagnosticJSONValue) -> String {
        switch value {
        case .object(let members):
            return "{" + members.map { quotedKeyToken($0.key).text + ":" + compactText(of: $0.value) }.joined(separator: ",") + "}"
        case .array(let elements):
            return "[" + elements.map(compactText(of:)).joined(separator: ",") + "]"
        case .string, .number, .bool, .null:
            return scalarToken(of: value)?.text ?? "null"
        }
    }

    static func scalarToken(of value: DiagnosticJSONValue) -> DiagnosticJSONToken? {
        switch value {
        case .string(let text): return DiagnosticJSONToken(text: "\"\(escaped(text))\"", kind: .string)
        case .number(let number): return DiagnosticJSONToken(text: number, kind: .number)
        case .bool(let flag): return DiagnosticJSONToken(text: flag ? "true" : "false", kind: .literal)
        case .null: return DiagnosticJSONToken(text: "null", kind: .literal)
        case .object, .array: return nil
        }
    }

    static func quotedKeyToken(_ key: String) -> DiagnosticJSONToken {
        DiagnosticJSONToken(text: "\"\(escaped(key))\"", kind: .key)
    }

    private static func appendLines(
        of value: DiagnosticJSONValue,
        key: String?,
        depth: Int,
        isLast: Bool,
        to lines: inout [DiagnosticJSONLine]
    ) {
        let keyTokens = key.map { [quotedKeyToken($0), DiagnosticJSONToken(text: ": ", kind: .punctuation)] } ?? []
        let separatorTokens = isLast ? [] : [DiagnosticJSONToken(text: ",", kind: .punctuation)]

        if let scalarToken = scalarToken(of: value) {
            lines.append(DiagnosticJSONLine(depth: depth, tokens: keyTokens + [scalarToken] + separatorTokens))
            return
        }

        let (openingBracket, closingBracket) = brackets(of: value)
        let children = childValues(of: value)
        guard !children.isEmpty else {
            let emptyContainerToken = DiagnosticJSONToken(text: openingBracket + closingBracket, kind: .punctuation)
            lines.append(DiagnosticJSONLine(depth: depth, tokens: keyTokens + [emptyContainerToken] + separatorTokens))
            return
        }

        lines.append(DiagnosticJSONLine(
            depth: depth,
            tokens: keyTokens + [DiagnosticJSONToken(text: openingBracket, kind: .punctuation)]
        ))
        for (childIndex, child) in children.enumerated() {
            appendLines(
                of: child.value,
                key: child.key,
                depth: depth + 1,
                isLast: childIndex == children.count - 1,
                to: &lines
            )
        }
        lines.append(DiagnosticJSONLine(
            depth: depth,
            tokens: [DiagnosticJSONToken(text: closingBracket, kind: .punctuation)] + separatorTokens
        ))
    }

    static func childEntries(
        of value: DiagnosticJSONValue,
        at path: DiagnosticJSONPath
    ) -> [(key: String?, path: DiagnosticJSONPath, value: DiagnosticJSONValue)] {
        switch value {
        case .object(let members):
            return members.map { (key: $0.key, path: path.appending(.key($0.key)), value: $0.value) }
        case .array(let elements):
            return elements.enumerated().map { (key: nil, path: path.appending(.index($0.offset)), value: $0.element) }
        case .string, .number, .bool, .null:
            return []
        }
    }

    private static func childValues(of value: DiagnosticJSONValue) -> [(key: String?, value: DiagnosticJSONValue)] {
        switch value {
        case .object(let members): return members.map { (key: $0.key, value: $0.value) }
        case .array(let elements): return elements.map { (key: nil, value: $0) }
        case .string, .number, .bool, .null: return []
        }
    }

    private static func brackets(of value: DiagnosticJSONValue) -> (opening: String, closing: String) {
        if case .array = value { return ("[", "]") }
        return ("{", "}")
    }

    private static func escaped(_ text: String) -> String {
        var escapedText = ""
        escapedText.reserveCapacity(text.utf8.count)
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": escapedText += "\\\""
            case "\\": escapedText += "\\\\"
            case "\n": escapedText += "\\n"
            case "\r": escapedText += "\\r"
            case "\t": escapedText += "\\t"
            case _ where scalar.value < 0x20: escapedText += String(format: "\\u%04x", scalar.value)
            default: escapedText.unicodeScalars.append(scalar)
            }
        }
        return escapedText
    }
}
