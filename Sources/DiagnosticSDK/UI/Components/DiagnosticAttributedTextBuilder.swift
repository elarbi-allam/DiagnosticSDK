import UIKit

extension NSAttributedString.Key {
    static let diagnosticJSONDepth = NSAttributedString.Key("DiagnosticJSONDepth")
}

enum DiagnosticAttributedTextBuilder {
    static let styledJSONCharacterLimit = 5_000_000

    private static let plainTextAttributes: [NSAttributedString.Key: Any] = [
        .font: UIFont.monospacedSystemFont(ofSize: DiagnosticJSONTheme.fontSize, weight: .regular),
        .foregroundColor: UIColor.label
    ]

    static func makeJSONText(for document: DiagnosticJSONDocument) -> NSAttributedString {
        guard document.prettyJSON.utf16.count <= styledJSONCharacterLimit else {
            return makePlainText(document.prettyJSON)
        }
        let tokenAttributesByKind = Dictionary(uniqueKeysWithValues: [DiagnosticJSONTokenKind.key, .string, .number, .literal, .punctuation].map { tokenKind in
            (tokenKind, [NSAttributedString.Key.font: DiagnosticJSONTheme.uiFont(for: tokenKind), .foregroundColor: DiagnosticJSONTheme.uiColor(for: tokenKind)])
        })
        var paragraphStylesByDepth: [Int: NSParagraphStyle] = [:]
        let jsonText = NSMutableAttributedString()
        let lastLineIndex = document.lines.count - 1
        for (lineIndex, line) in document.lines.enumerated() {
            let lineStart = jsonText.length
            for token in line.tokens {
                jsonText.append(NSAttributedString(string: token.text, attributes: tokenAttributesByKind[token.kind]))
            }
            if lineIndex < lastLineIndex {
                jsonText.append(NSAttributedString(string: "\n", attributes: plainTextAttributes))
            }
            let indentedDepth = DiagnosticJSONTheme.indentedDepth(of: line.depth)
            let paragraphStyle = paragraphStylesByDepth[indentedDepth] ?? makeJSONParagraphStyle(indentedDepth: indentedDepth)
            paragraphStylesByDepth[indentedDepth] = paragraphStyle
            jsonText.addAttributes(
                [.paragraphStyle: paragraphStyle, .diagnosticJSONDepth: indentedDepth],
                range: NSRange(location: lineStart, length: jsonText.length - lineStart)
            )
        }
        return jsonText
    }

    static func makePlainText(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: plainTextAttributes)
    }

    private static func makeJSONParagraphStyle(indentedDepth: Int) -> NSParagraphStyle {
        let indentation = DiagnosticJSONTheme.indentation(forDepth: indentedDepth)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.firstLineHeadIndent = indentation
        paragraphStyle.headIndent = indentation
        paragraphStyle.paragraphSpacing = DiagnosticJSONTheme.lineSpacing
        return paragraphStyle
    }
}

final class DiagnosticJSONGuideLayoutManager: NSLayoutManager {
    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        guard let textStorage else { return }
        enumerateLineFragments(forGlyphRange: glyphsToShow) { lineFragmentRect, _, _, lineGlyphRange, _ in
            let characterIndex = self.characterIndexForGlyph(at: lineGlyphRange.location)
            guard characterIndex < textStorage.length,
                  let depth = textStorage.attribute(.diagnosticJSONDepth, at: characterIndex, effectiveRange: nil) as? Int,
                  depth > 0 else { return }
            for level in 0..<depth {
                DiagnosticJSONTheme.guideUIColor(forLevel: level).setFill()
                UIRectFill(CGRect(
                    x: origin.x + CGFloat(level) * DiagnosticJSONTheme.indentationWidth + DiagnosticJSONTheme.guideInset,
                    y: origin.y + lineFragmentRect.minY,
                    width: 1,
                    height: lineFragmentRect.height
                ))
            }
        }
    }
}
