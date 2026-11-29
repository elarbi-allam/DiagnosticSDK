import Combine
import SwiftUI

enum DiagnosticFullScreenSearchMatches: Equatable {
    case none
    case textRanges([NSRange])
    case jsonPaths([DiagnosticJSONPath])

    init(query: String, in text: DiagnosticFullScreenText, presentation: DiagnosticJSONPresentation) {
        guard !query.isEmpty else {
            self = .none
            return
        }
        if case .json(let document) = text, presentation == .tree {
            self = .jsonPaths(DiagnosticTextSearch.matchingPaths(of: query, in: document.root))
        } else {
            self = .textRanges(DiagnosticTextSearch.matchingRanges(of: query, in: text.searchableText))
        }
    }

    var count: Int {
        switch self {
        case .none: return 0
        case .textRanges(let textRanges): return textRanges.count
        case .jsonPaths(let jsonPaths): return jsonPaths.count
        }
    }
}

@MainActor
final class DiagnosticFullScreenSearchViewModel: ObservableObject {
    private static let queryDebounceInterval: DispatchQueue.SchedulerTimeType.Stride = .milliseconds(250)

    @Published var isSearchPresented = false
    @Published var query = ""
    @Published var presentation = DiagnosticJSONPresentation.tree
    @Published private(set) var matches = DiagnosticFullScreenSearchMatches.none
    @Published private(set) var matchedQuery = ""
    @Published private(set) var currentMatchIndex = 0

    private var searchCancellable: AnyCancellable?

    init(text: DiagnosticFullScreenText) {
        let searchQueue = DispatchQueue(label: "com.diagnosticsdk.fullscreen.search", qos: .userInitiated)
        searchCancellable = Publishers.CombineLatest(
            $query
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .removeDuplicates()
                .debounce(for: Self.queryDebounceInterval, scheduler: DispatchQueue.main),
            $presentation.removeDuplicates()
        )
        .receive(on: searchQueue)
        .map { query, presentation in
            (query, DiagnosticFullScreenSearchMatches(query: query, in: text, presentation: presentation))
        }
        .receive(on: DispatchQueue.main)
        .sink { [weak self] matchedQuery, matches in
            guard let self, self.isSearchPresented else { return }
            self.matchedQuery = matchedQuery
            self.matches = matches
            self.currentMatchIndex = 0
        }
    }

    var textMatchRanges: [NSRange] {
        guard case .textRanges(let textRanges) = matches else { return [] }
        return textRanges
    }

    var currentTextMatchRange: NSRange? {
        textMatchRanges.indices.contains(currentMatchIndex) ? textMatchRanges[currentMatchIndex] : nil
    }

    var jsonMatchPaths: [DiagnosticJSONPath] {
        guard case .jsonPaths(let jsonPaths) = matches else { return [] }
        return jsonPaths
    }

    var currentJSONMatchPath: DiagnosticJSONPath? {
        jsonMatchPaths.indices.contains(currentMatchIndex) ? jsonMatchPaths[currentMatchIndex] : nil
    }

    var matchPositionDescription: String? {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        guard matches.count > 0 else { return "No results" }
        let totalDescription = matches.count >= DiagnosticTextSearch.maximumMatchCount ? "\(matches.count)+" : "\(matches.count)"
        return "\(currentMatchIndex + 1) of \(totalDescription)"
    }

    func presentSearch() {
        isSearchPresented = true
    }

    func dismissSearch() {
        isSearchPresented = false
        query = ""
        matchedQuery = ""
        matches = .none
        currentMatchIndex = 0
    }

    func showNextMatch() {
        guard matches.count > 0 else { return }
        currentMatchIndex = (currentMatchIndex + 1) % matches.count
    }

    func showPreviousMatch() {
        guard matches.count > 0 else { return }
        currentMatchIndex = (currentMatchIndex - 1 + matches.count) % matches.count
    }
}

struct DiagnosticFullScreenSearchBar: View {
    @ObservedObject var viewModel: DiagnosticFullScreenSearchViewModel

    @FocusState private var isQueryFieldFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField(verbatim: "Search", text: $viewModel.query)
                    .textInputAutocapitalization(.never)
                    .disableAutocorrection(true)
                    .submitLabel(.search)
                    .focused($isQueryFieldFocused)
                    .onSubmit(viewModel.showNextMatch)
                if let matchPositionDescription = viewModel.matchPositionDescription {
                    Text(verbatim: matchPositionDescription)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

            matchNavigationButton(systemImage: "chevron.up", accessibilityLabel: "Previous match", action: viewModel.showPreviousMatch)
            matchNavigationButton(systemImage: "chevron.down", accessibilityLabel: "Next match", action: viewModel.showNextMatch)

            Button(verbatim: "Cancel", action: viewModel.dismissSearch)
                .font(.subheadline)
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .onAppear { isQueryFieldFocused = true }
    }

    private func matchNavigationButton(systemImage: String, accessibilityLabel: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.borderless)
        .disabled(viewModel.matches.count == 0)
        .accessibilityLabel(verbatim: accessibilityLabel)
    }
}

enum DiagnosticSearchHighlightStyle {
    static let matchUIColor = UIColor.systemYellow.withAlphaComponent(0.3)
    static let currentMatchUIColor = UIColor.systemOrange.withAlphaComponent(0.55)

    static var matchColor: Color { Color(matchUIColor) }
    static var currentMatchColor: Color { Color(currentMatchUIColor) }
}
