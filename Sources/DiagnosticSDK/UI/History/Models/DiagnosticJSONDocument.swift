import Foundation

final class DiagnosticJSONDocument: @unchecked Sendable {
    static let previewLineLimit = 14
    static let previewCharacterLimit = 4_000
    static let previewValueLengthLimit = 120

    let root: DiagnosticJSONValue
    let lines: [DiagnosticJSONLine]
    let previewLines: [DiagnosticJSONLine]
    let requiresFullScreen: Bool
    let replayFieldEndpoint: ReplayEndpoint?

    private let prettyJSONCache: LockedValue<String?>
    private let styledTextCache = LockedValue<NSAttributedString?>(nil)
    private let previewStyledTextCache = LockedValue<NSAttributedString?>(nil)

    convenience init?(jsonData: Data) {
        guard let root = DiagnosticJSONParser.parse(jsonData) else { return nil }
        self.init(root: root)
    }

    convenience init?(jsonText: String) {
        self.init(jsonData: Data(jsonText.utf8))
    }

    convenience init(root: DiagnosticJSONValue) {
        let lines = DiagnosticJSONPrinter.lines(of: root)
        let isShortEnoughForPreview = lines.count <= Self.previewLineLimit
        let prettyJSON = isShortEnoughForPreview ? DiagnosticJSONPrinter.prettyText(of: lines) : nil
        let requiresFullScreen = !isShortEnoughForPreview
            || (prettyJSON?.count ?? 0) > Self.previewCharacterLimit
            || lines.contains { line in line.tokens.contains { $0.text.count > Self.previewValueLengthLimit } }
        self.init(
            root: root,
            lines: lines,
            prettyJSON: prettyJSON,
            requiresFullScreen: requiresFullScreen,
            replayFieldEndpoint: nil
        )
    }

    private init(
        root: DiagnosticJSONValue,
        lines: [DiagnosticJSONLine],
        prettyJSON: String?,
        requiresFullScreen: Bool,
        replayFieldEndpoint: ReplayEndpoint?
    ) {
        self.root = root
        self.lines = lines
        self.prettyJSONCache = LockedValue(prettyJSON)
        self.requiresFullScreen = requiresFullScreen
        self.previewLines = requiresFullScreen ? Array(lines.prefix(Self.previewLineLimit)) : lines
        self.replayFieldEndpoint = replayFieldEndpoint
    }

    var offersFullScreen: Bool {
        requiresFullScreen || (replayFieldEndpoint != nil && (root.childCount ?? 0) > 0)
    }

    func withReplayFieldEndpoint(_ replayFieldEndpoint: ReplayEndpoint?) -> DiagnosticJSONDocument {
        DiagnosticJSONDocument(
            root: root,
            lines: lines,
            prettyJSON: prettyJSONCache.value,
            requiresFullScreen: requiresFullScreen,
            replayFieldEndpoint: replayFieldEndpoint
        )
    }

    var prettyJSON: String {
        if let cachedPrettyJSON = prettyJSONCache.value {
            return cachedPrettyJSON
        }
        let prettyJSON = DiagnosticJSONPrinter.prettyText(of: lines)
        prettyJSONCache.update(prettyJSON)
        return prettyJSON
    }

    func previewStyledText() -> NSAttributedString {
        if let cachedPreviewStyledText = previewStyledTextCache.value {
            return cachedPreviewStyledText
        }
        let previewStyledText = DiagnosticAttributedTextBuilder.makeJSONText(of: previewLines, maximumTokenLength: Self.previewValueLengthLimit)
        previewStyledTextCache.update(previewStyledText)
        return previewStyledText
    }

    func styledText() -> NSAttributedString {
        if let cachedStyledText = styledTextCache.value {
            return cachedStyledText
        }
        let styledText = DiagnosticAttributedTextBuilder.makeJSONText(for: self)
        styledTextCache.update(styledText)
        return styledText
    }
}
