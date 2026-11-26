import SwiftUI

struct DiagnosticJSONLinesView: View {
    let lines: [DiagnosticJSONLine]
    let maxTokenLength: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(lines.indices, id: \.self) { lineIndex in
                lineView(lines[lineIndex])
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func lineView(_ line: DiagnosticJSONLine) -> some View {
        HStack(alignment: .top, spacing: 0) {
            DiagnosticJSONDepthGuides(depth: line.depth)
            styledText(of: line)
                .padding(.vertical, DiagnosticJSONTheme.lineSpacing / 2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func styledText(of line: DiagnosticJSONLine) -> Text {
        line.tokens.reduce(Text(verbatim: "")) { styledLine, token in
            styledLine + Text(truncated(token.text))
                .font(DiagnosticJSONTheme.font(for: token.kind))
                .foregroundColor(DiagnosticJSONTheme.color(for: token.kind))
        }
    }

    private func truncated(_ text: String) -> String {
        guard text.count > maxTokenLength else { return text }
        return String(text.prefix(maxTokenLength)) + "…"
    }
}

struct DiagnosticJSONDepthGuides: View {
    let depth: Int

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<DiagnosticJSONTheme.indentedDepth(of: depth), id: \.self) { level in
                DiagnosticJSONTheme.guideColor(forLevel: level)
                    .frame(width: 1)
                    .padding(.leading, DiagnosticJSONTheme.guideInset)
                    .padding(.trailing, DiagnosticJSONTheme.indentationWidth - DiagnosticJSONTheme.guideInset - 1)
            }
        }
        .accessibilityHidden(true)
    }
}

struct DiagnosticJSONFieldMenu: View {
    let path: DiagnosticJSONPath
    let value: DiagnosticJSONValue
    let replayFieldEndpoint: ReplayEndpoint?

    private var isReplayIgnorable: Bool {
        replayFieldEndpoint != nil && ReplayManager.shared.isReplayActive && (value.childCount ?? 0) == 0
    }

    var body: some View {
        Button {
            UIPasteboard.general.string = DiagnosticJSONPrinter.copyableText(of: value)
        } label: {
            Label(verbatim: "Copy Value", systemImage: "doc.on.doc")
        }
        if path != .root {
            Button {
                UIPasteboard.general.string = path.displayText
            } label: {
                Label(verbatim: "Copy Path", systemImage: "point.topleft.down.curvedto.point.bottomright.up")
                Text(path.displayText)
            }
        }
        if isReplayIgnorable, let replayFieldEndpoint {
            Menu {
                ForEach(ReplayRuleScopeChoice.allCases, id: \.self) { scopeChoice in
                    Button {
                        ReplayManager.shared.ignore(.bodyField(at: path, scope: scopeChoice == .everywhere ? .everywhere : .endpoint(replayFieldEndpoint)))
                    } label: {
                        Label(verbatim: scopeChoice.title, systemImage: scopeChoice.symbolName)
                    }
                }
            } label: {
                Label(verbatim: "Ignore for Replay", systemImage: "eye.slash")
            }
        }
    }
}

struct DiagnosticJSONPreviewBlock: View {
    let document: DiagnosticJSONDocument
    let sheetTitle: String

    @Environment(\.diagnosticFullScreenPresenter) private var fullScreenPresenter

    private let copyActionTextGutter: CGFloat = 32

    init(document: DiagnosticJSONDocument, sheetTitle: String = "JSON") {
        self.document = document
        self.sheetTitle = sheetTitle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DiagnosticJSONLinesView(
                lines: document.previewLines,
                maxTokenLength: DiagnosticJSONDocument.previewValueLengthLimit
            )
            .padding(.trailing, copyActionTextGutter)

            if document.offersFullScreen, let fullScreenPresenter {
                DiagnosticViewFullButton {
                    fullScreenPresenter(DiagnosticFullScreenContent(title: sheetTitle, kind: .text(.json(document))))
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.secondary.opacity(0.22), lineWidth: 0.5)
        )
        .copyableOverlay(text: document.prettyJSON, accessibilityLabel: "Copy JSON")
    }
}
