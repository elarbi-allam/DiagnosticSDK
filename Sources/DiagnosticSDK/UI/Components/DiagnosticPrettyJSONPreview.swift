import SwiftUI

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

struct DiagnosticJSONDisclosureIndicator: View {
    let row: DiagnosticJSONTreeRow

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(.secondary)
            .rotationEffect(.degrees(row.isExpanded ? 90 : 0))
            .opacity(row.isExpandable ? 1 : 0)
            .frame(width: 12)
    }
}

struct DiagnosticJSONFieldMenu: View {
    let path: DiagnosticJSONPath
    let value: DiagnosticJSONValue
    let replayFieldEndpoint: ReplayEndpoint?
    var onCopy: () -> Void = {}

    private var isReplayIgnorable: Bool {
        replayFieldEndpoint != nil && ReplayManager.shared.isReplayActive && (value.childCount ?? 0) == 0
    }

    var body: some View {
        Button {
            DiagnosticPasteboard.copyCapturedText(DiagnosticJSONPrinter.copyableText(of: value))
            onCopy()
        } label: {
            Label(verbatim: "Copy Value", systemImage: "doc.on.doc")
        }
        if path != .root {
            Button {
                UIPasteboard.general.string = path.displayText
                onCopy()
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

    init(document: DiagnosticJSONDocument, sheetTitle: String = "JSON") {
        self.document = document
        self.sheetTitle = sheetTitle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            DiagnosticSelectableText(attributedText: document.previewStyledText())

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
    }
}
