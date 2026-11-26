import SwiftUI

enum DiagnosticFullScreenText {
    case json(DiagnosticJSONDocument)
    case plain(String)

    var copyableText: String {
        switch self {
        case .json(let document): return document.prettyJSON
        case .plain(let text): return text
        }
    }

    var copyAccessibilityLabel: String {
        switch self {
        case .json: return "Copy JSON"
        case .plain: return "Copy text"
        }
    }

    func makeAttributedText() -> NSAttributedString {
        switch self {
        case .json(let document):
            return document.styledText()
        case .plain(let text):
            return DiagnosticAttributedTextBuilder.makePlainText(text)
        }
    }
}

enum DiagnosticJSONPresentation: String, CaseIterable, Identifiable {
    case tree = "Tree"
    case text = "Text"

    var id: Self { self }
}

struct DiagnosticFullScreenTextSheet: View {
    let title: String
    let text: DiagnosticFullScreenText

    @Environment(\.dismiss) private var dismiss
    @State private var attributedText: NSAttributedString?
    @State private var jsonPresentation: DiagnosticJSONPresentation = .tree
    @State private var hasPresentedJSONText = false

    var body: some View {
        NavigationView {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color(.systemBackground))
                .navigationBarTitle(title, displayMode: .inline)
                .navigationBarItems(trailing: Button(verbatim: "Done") { dismiss() })
        }
    }

    @ViewBuilder
    private var content: some View {
        if case .json(let document) = text {
            VStack(spacing: 0) {
                Picker(verbatim: "Presentation", selection: $jsonPresentation) {
                    ForEach(DiagnosticJSONPresentation.allCases) { presentation in
                        Text(presentation.rawValue).tag(presentation)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                ZStack {
                    DiagnosticJSONTreeView(document: document)
                        .copyableOverlay(text: text.copyableText, accessibilityLabel: text.copyAccessibilityLabel)
                        .presented(jsonPresentation == .tree)
                    if hasPresentedJSONText {
                        textContent
                            .presented(jsonPresentation == .text)
                    }
                }
            }
            .onChange(of: jsonPresentation) { presentation in
                if presentation == .text {
                    hasPresentedJSONText = true
                }
            }
        } else {
            textContent
        }
    }

    @ViewBuilder
    private var textContent: some View {
        Group {
            if let attributedText {
                DiagnosticReadOnlyTextView(attributedText: attributedText)
                    .copyableOverlay(text: text.copyableText, accessibilityLabel: text.copyAccessibilityLabel)
            } else {
                ProgressView(verbatim: "Formatting…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task { await loadAttributedTextIfNeeded() }
    }

    @MainActor
    private func loadAttributedTextIfNeeded() async {
        guard attributedText == nil else { return }
        let fullScreenText = text
        attributedText = await Task.detached(priority: .userInitiated) {
            fullScreenText.makeAttributedText()
        }.value
    }
}

private extension View {
    func presented(_ isPresented: Bool) -> some View {
        opacity(isPresented ? 1 : 0)
            .allowsHitTesting(isPresented)
            .accessibilityHidden(!isPresented)
    }
}
