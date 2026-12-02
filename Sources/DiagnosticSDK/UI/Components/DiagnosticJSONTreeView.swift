import Combine
import SwiftUI

@MainActor
final class DiagnosticJSONTreeViewModel: ObservableObject {
    @Published private(set) var rows: [DiagnosticJSONTreeRow]
    @Published private(set) var fullyShownValuePaths: Set<DiagnosticJSONPath> = []

    private let root: DiagnosticJSONValue
    private var expandedPaths: Set<DiagnosticJSONPath>

    init(root: DiagnosticJSONValue) {
        let expandedPaths = DiagnosticJSONTree.initiallyExpandedPaths(of: root)
        self.root = root
        self.expandedPaths = expandedPaths
        self.rows = DiagnosticJSONTree.rows(of: root, expandedPaths: expandedPaths)
    }

    func isValueTruncated(in row: DiagnosticJSONTreeRow) -> Bool {
        DiagnosticJSONTree.isLongValue(row.value) && !fullyShownValuePaths.contains(row.path)
    }

    func toggle(_ row: DiagnosticJSONTreeRow) {
        guard row.isExpandable else {
            toggleFullValue(of: row)
            return
        }
        if expandedPaths.contains(row.path) {
            expandedPaths.remove(row.path)
        } else {
            expandedPaths.insert(row.path)
        }
        rows = DiagnosticJSONTree.rows(of: root, expandedPaths: expandedPaths)
    }

    func reveal(_ paths: [DiagnosticJSONPath]) {
        let pathsToExpand = Set(paths.flatMap(DiagnosticTextSearch.ancestorPaths(of:))).subtracting(expandedPaths)
        guard !pathsToExpand.isEmpty else { return }
        expandedPaths.formUnion(pathsToExpand)
        rows = DiagnosticJSONTree.rows(of: root, expandedPaths: expandedPaths)
    }

    private func toggleFullValue(of row: DiagnosticJSONTreeRow) {
        guard DiagnosticJSONTree.isLongValue(row.value) else { return }
        if fullyShownValuePaths.contains(row.path) {
            fullyShownValuePaths.remove(row.path)
        } else {
            fullyShownValuePaths.insert(row.path)
        }
    }
}

struct DiagnosticJSONTreeView: View {
    private static let truncatedValueLineCount = 3

    let replayFieldEndpoint: ReplayEndpoint?
    let searchQuery: String
    let searchMatchPaths: [DiagnosticJSONPath]
    let currentSearchMatchPath: DiagnosticJSONPath?

    @StateObject private var viewModel: DiagnosticJSONTreeViewModel

    init(
        document: DiagnosticJSONDocument,
        searchQuery: String = "",
        searchMatchPaths: [DiagnosticJSONPath] = [],
        currentSearchMatchPath: DiagnosticJSONPath? = nil
    ) {
        replayFieldEndpoint = document.replayFieldEndpoint
        self.searchQuery = searchQuery
        self.searchMatchPaths = searchMatchPaths
        self.currentSearchMatchPath = currentSearchMatchPath
        _viewModel = StateObject(wrappedValue: DiagnosticJSONTreeViewModel(root: document.root))
    }

    var body: some View {
        let searchMatchPathSet = Set(searchMatchPaths)
        ScrollViewReader { scrollProxy in
            List(viewModel.rows) { row in
                rowView(row, searchHighlightColor: searchHighlightColor(of: row, among: searchMatchPathSet))
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                    .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 0)
            .onChange(of: searchMatchPaths) { searchMatchPaths in
                viewModel.reveal(searchMatchPaths)
                scroll(to: currentSearchMatchPath, with: scrollProxy)
            }
            .onChange(of: currentSearchMatchPath) { currentSearchMatchPath in
                scroll(to: currentSearchMatchPath, with: scrollProxy)
            }
        }
    }

    private func searchHighlightColor(of row: DiagnosticJSONTreeRow, among searchMatchPathSet: Set<DiagnosticJSONPath>) -> Color? {
        if row.path == currentSearchMatchPath {
            return DiagnosticSearchHighlightStyle.currentMatchColor
        }
        return searchMatchPathSet.contains(row.path) ? DiagnosticSearchHighlightStyle.matchColor : nil
    }

    private func scroll(to searchMatchPath: DiagnosticJSONPath?, with scrollProxy: ScrollViewProxy) {
        guard let searchMatchPath else { return }
        viewModel.reveal([searchMatchPath])
        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.2)) {
                scrollProxy.scrollTo(searchMatchPath, anchor: .center)
            }
        }
    }

    private func rowView(_ row: DiagnosticJSONTreeRow, searchHighlightColor: Color?) -> some View {
        HStack(alignment: .top, spacing: 0) {
            DiagnosticJSONDepthGuides(depth: row.depth)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                disclosureIndicator(of: row)
                VStack(alignment: .leading, spacing: 2) {
                    Text(rowText(of: row, searchHighlightColor: searchHighlightColor))
                        .lineLimit(viewModel.isValueTruncated(in: row) ? Self.truncatedValueLineCount : nil)
                    if DiagnosticJSONTree.isLongValue(row.value) {
                        Text(verbatim: viewModel.isValueTruncated(in: row) ? "Show more" : "Show less")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.accentColor)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 5)
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.15)) {
                viewModel.toggle(row)
            }
        }
        .contextMenu {
            DiagnosticJSONFieldMenu(path: row.path, value: row.value, replayFieldEndpoint: replayFieldEndpoint)
        }
        .accessibilityAddTraits(row.isExpandable ? .isButton : [])
        .accessibilityValue(verbatim: row.isExpandable ? (row.isExpanded ? "Expanded" : "Collapsed") : "")
    }

    @ViewBuilder
    private func disclosureIndicator(of row: DiagnosticJSONTreeRow) -> some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(.secondary)
            .rotationEffect(.degrees(row.isExpanded ? 90 : 0))
            .opacity(row.isExpandable ? 1 : 0)
            .frame(width: 12)
    }

    private func rowText(of row: DiagnosticJSONTreeRow, searchHighlightColor: Color?) -> AttributedString {
        var rowText = AttributedString()
        switch row.label {
        case .root:
            rowText += token(row.value.childCount == nil ? "" : "root ", kind: .punctuation)
        case .key(let key):
            rowText += token(DiagnosticJSONPrinter.quotedKeyToken(key).text, kind: .key, searchHighlightColor: searchHighlightColor)
            rowText += token(": ", kind: .punctuation)
        case .index(let index):
            rowText += token("[\(index)] ", kind: .punctuation)
        }
        switch row.value {
        case .object(let members):
            rowText += token(members.isEmpty ? "{}" : "{\(members.count)}", kind: .punctuation)
        case .array(let elements):
            rowText += token(elements.isEmpty ? "[]" : "[\(elements.count)]", kind: .punctuation)
        case .string, .number, .bool, .null:
            if let scalarToken = DiagnosticJSONPrinter.scalarToken(of: row.value) {
                rowText += token(scalarToken.text, kind: scalarToken.kind, searchHighlightColor: searchHighlightColor)
            }
        }
        return rowText
    }

    private func token(_ text: String, kind: DiagnosticJSONTokenKind, searchHighlightColor: Color? = nil) -> AttributedString {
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
