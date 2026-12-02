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
        return makeJSONText(of: document.lines, maximumTokenLength: nil)
    }

    static func makeJSONText(of lines: [DiagnosticJSONLine], maximumTokenLength: Int?) -> NSAttributedString {
        let tokenAttributesByKind = Dictionary(uniqueKeysWithValues: [DiagnosticJSONTokenKind.key, .string, .number, .literal, .punctuation].map { tokenKind in
            (tokenKind, [NSAttributedString.Key.font: DiagnosticJSONTheme.uiFont(for: tokenKind), .foregroundColor: DiagnosticJSONTheme.uiColor(for: tokenKind)])
        })
        var paragraphStylesByDepth: [Int: NSParagraphStyle] = [:]
        let jsonText = NSMutableAttributedString()
        let lastLineIndex = lines.count - 1
        for (lineIndex, line) in lines.enumerated() {
            let lineStart = jsonText.length
            for token in line.tokens {
                jsonText.append(NSAttributedString(string: truncated(token.text, to: maximumTokenLength), attributes: tokenAttributesByKind[token.kind]))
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

    static func makeFullURLText(_ url: String) -> NSAttributedString {
        NSAttributedString(string: url, attributes: [
            .font: UIFont.preferredFont(forTextStyle: .callout),
            .foregroundColor: UIColor.label,
            .paragraphStyle: characterWrappingParagraphStyle
        ])
    }

    static func makeURLPartsText(_ parts: RequestURLParts) -> NSAttributedString {
        let calloutFont = UIFont.preferredFont(forTextStyle: .callout)
        let urlPartsText = NSMutableAttributedString(string: parts.baseURL, attributes: [
            .font: calloutFont,
            .foregroundColor: UIColor.secondaryLabel,
            .paragraphStyle: characterWrappingParagraphStyle
        ])
        urlPartsText.append(NSAttributedString(string: parts.path, attributes: [
            .font: UIFont.systemFont(ofSize: calloutFont.pointSize, weight: .semibold),
            .foregroundColor: UIColor.label,
            .paragraphStyle: characterWrappingParagraphStyle
        ]))
        let queryFont = UIFont.monospacedSystemFont(ofSize: UIFont.preferredFont(forTextStyle: .footnote).pointSize, weight: .regular)
        for queryParameter in parts.queryParameters {
            urlPartsText.append(NSAttributedString(string: "\n" + (queryParameter.id == 0 ? "?" : "&"), attributes: [.font: queryFont, .foregroundColor: UIColor.secondaryLabel]))
            urlPartsText.append(NSAttributedString(string: queryParameter.name, attributes: [.font: queryFont, .foregroundColor: DiagnosticJSONTheme.uiColor(for: .key)]))
            urlPartsText.append(NSAttributedString(string: " = ", attributes: [.font: queryFont, .foregroundColor: UIColor.secondaryLabel]))
            urlPartsText.append(NSAttributedString(string: queryParameter.value, attributes: [.font: queryFont, .foregroundColor: UIColor.label]))
        }
        return urlPartsText
    }

    private static let characterWrappingParagraphStyle: NSParagraphStyle = {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineBreakMode = .byCharWrapping
        return paragraphStyle
    }()

    private static func truncated(_ text: String, to maximumLength: Int?) -> String {
        guard let maximumLength, text.count > maximumLength else { return text }
        return String(text.prefix(maximumLength)) + "…"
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
    var searchMatchRanges: [NSRange] = []
    var currentSearchMatchRange: NSRange?

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        drawSearchMatches(forGlyphRange: glyphsToShow, at: origin)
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

    private func drawSearchMatches(forGlyphRange glyphsToShow: NSRange, at origin: CGPoint) {
        guard !searchMatchRanges.isEmpty, let textContainer = textContainers.first else { return }
        let visibleCharacterRange = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        for searchMatchRange in searchMatchRanges where NSIntersectionRange(searchMatchRange, visibleCharacterRange).length > 0 {
            let highlightColor = searchMatchRange == currentSearchMatchRange
                ? DiagnosticSearchHighlightStyle.currentMatchUIColor
                : DiagnosticSearchHighlightStyle.matchUIColor
            highlightColor.setFill()
            let matchGlyphRange = glyphRange(forCharacterRange: searchMatchRange, actualCharacterRange: nil)
            enumerateEnclosingRects(
                forGlyphRange: matchGlyphRange,
                withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                in: textContainer
            ) { enclosingRect, _ in
                UIBezierPath(roundedRect: enclosingRect.offsetBy(dx: origin.x, dy: origin.y), cornerRadius: 2).fill()
            }
        }
    }
}
