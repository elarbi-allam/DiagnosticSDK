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

    var searchableText: String {
        switch self {
        case .json(let document): return document.styledText().string
        case .plain(let text): return text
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
    @StateObject private var searchViewModel: DiagnosticFullScreenSearchViewModel
    @State private var attributedText: NSAttributedString?
    @State private var hasPresentedJSONText = false

    init(title: String, text: DiagnosticFullScreenText) {
        self.title = title
        self.text = text
        _searchViewModel = StateObject(wrappedValue: DiagnosticFullScreenSearchViewModel(text: text))
    }

    var body: some View {
        NavigationView {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(Color(.systemBackground))
                .navigationBarTitle(title, displayMode: .inline)
                .fullScreenSheetActions(
                    copying: text.copyableText,
                    copyAccessibilityLabel: text.copyAccessibilityLabel,
                    onSearch: searchAction,
                    onDone: { dismiss() }
                )
                .animation(.easeInOut(duration: 0.2), value: searchViewModel.isSearchPresented)
        }
    }

    private var searchAction: (() -> Void)? {
        guard !searchViewModel.isSearchPresented else { return nil }
        let searchViewModel = searchViewModel
        return { searchViewModel.presentSearch() }
    }

    @ViewBuilder
    private var searchBar: some View {
        if searchViewModel.isSearchPresented {
            DiagnosticFullScreenSearchBar(viewModel: searchViewModel)
                .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    @ViewBuilder
    private var content: some View {
        if case .json(let document) = text {
            VStack(spacing: 0) {
                Picker(verbatim: "Presentation", selection: $searchViewModel.presentation) {
                    ForEach(DiagnosticJSONPresentation.allCases) { presentation in
                        Text(presentation.rawValue).tag(presentation)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)

                searchBar

                ZStack {
                    DiagnosticJSONTreeView(
                        document: document,
                        searchQuery: searchViewModel.matchedQuery,
                        searchMatchPaths: searchViewModel.jsonMatchPaths,
                        currentSearchMatchPath: searchViewModel.currentJSONMatchPath
                    )
                    .presented(searchViewModel.presentation == .tree)
                    if hasPresentedJSONText {
                        textContent
                            .presented(searchViewModel.presentation == .text)
                    }
                }
            }
            .onChange(of: searchViewModel.presentation) { presentation in
                if presentation == .text {
                    hasPresentedJSONText = true
                }
            }
        } else {
            VStack(spacing: 0) {
                searchBar
                textContent
            }
        }
    }

    @ViewBuilder
    private var textContent: some View {
        Group {
            if let attributedText {
                DiagnosticReadOnlyTextView(
                    attributedText: attributedText,
                    searchMatchRanges: searchViewModel.textMatchRanges,
                    currentSearchMatchRange: searchViewModel.currentTextMatchRange
                )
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
