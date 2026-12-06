import SwiftUI

enum DiagnosticJSONTreeRowText {

    static func attributedText(
        of row: DiagnosticJSONTreeRow,
        searchQuery: String = "",
        searchHighlightColor: Color? = nil
    ) -> AttributedString {
        attributedLabel(of: row, searchQuery: searchQuery, searchHighlightColor: searchHighlightColor)
            + attributedValue(of: row.value, searchQuery: searchQuery, searchHighlightColor: searchHighlightColor)
    }

    static func attributedLabel(
        of row: DiagnosticJSONTreeRow,
        searchQuery: String = "",
        searchHighlightColor: Color? = nil
    ) -> AttributedString {
        switch row.label {
        case .root:
            return token(row.value.childCount == nil ? "" : "root ", kind: .punctuation)
        case .key(let key):
            return token(DiagnosticJSONPrinter.quotedKeyToken(key).text, kind: .key, searchQuery: searchQuery, searchHighlightColor: searchHighlightColor)
                + token(": ", kind: .punctuation)
        case .index(let index):
            return token("[\(index)] ", kind: .punctuation)
        }
    }

    private static func attributedValue(
        of value: DiagnosticJSONValue,
        searchQuery: String,
        searchHighlightColor: Color?
    ) -> AttributedString {
        switch value {
        case .object(let members):
            return token(members.isEmpty ? "{}" : "{\(members.count)}", kind: .punctuation)
        case .array(let elements):
            return token(elements.isEmpty ? "[]" : "[\(elements.count)]", kind: .punctuation)
        case .string, .number, .bool, .null:
            guard let scalarToken = DiagnosticJSONPrinter.scalarToken(of: value) else { return AttributedString() }
            return token(scalarToken.text, kind: scalarToken.kind, searchQuery: searchQuery, searchHighlightColor: searchHighlightColor)
        }
    }

    private static func token(
        _ text: String,
        kind: DiagnosticJSONTokenKind,
        searchQuery: String = "",
        searchHighlightColor: Color? = nil
    ) -> AttributedString {
        var styledToken = AttributedString(text)
        styledToken.font = DiagnosticJSONTheme.font(for: kind)
        styledToken.foregroundColor = DiagnosticJSONTheme.color(for: kind)
        guard let searchHighlightColor, !searchQuery.isEmpty else { return styledToken }
        var searchStartIndex = text.startIndex
        while let matchRange = text.range(of: searchQuery, options: .caseInsensitive, range: searchStartIndex..<text.endIndex),
              let highlightedRange = Range(matchRange, in: styledToken) {
            styledToken[highlightedRange].backgroundColor = searchHighlightColor
            searchStartIndex = matchRange.upperBound
        }
        return styledToken
    }
}
