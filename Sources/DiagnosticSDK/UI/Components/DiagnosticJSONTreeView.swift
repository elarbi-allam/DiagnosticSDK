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

    @StateObject private var viewModel: DiagnosticJSONTreeViewModel

    init(document: DiagnosticJSONDocument) {
        replayFieldEndpoint = document.replayFieldEndpoint
        _viewModel = StateObject(wrappedValue: DiagnosticJSONTreeViewModel(root: document.root))
    }

    var body: some View {
        List(viewModel.rows) { row in
            rowView(row)
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                .listRowSeparator(.hidden)
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 0)
    }

    private func rowView(_ row: DiagnosticJSONTreeRow) -> some View {
        HStack(alignment: .top, spacing: 0) {
            DiagnosticJSONDepthGuides(depth: row.depth)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                disclosureIndicator(of: row)
                VStack(alignment: .leading, spacing: 2) {
                    rowText(of: row)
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

    private func rowText(of row: DiagnosticJSONTreeRow) -> Text {
        labelText(of: row) + valueText(of: row)
    }

    private func labelText(of row: DiagnosticJSONTreeRow) -> Text {
        switch row.label {
        case .root:
            return token(row.value.childCount == nil ? "" : "root ", kind: .punctuation)
        case .key(let key):
            return token(DiagnosticJSONPrinter.quotedKeyToken(key).text, kind: .key) + token(": ", kind: .punctuation)
        case .index(let index):
            return token("[\(index)] ", kind: .punctuation)
        }
    }

    private func valueText(of row: DiagnosticJSONTreeRow) -> Text {
        if let scalarToken = DiagnosticJSONPrinter.scalarToken(of: row.value) {
            return token(scalarToken.text, kind: scalarToken.kind)
        }
        switch row.value {
        case .object(let members): return token(members.isEmpty ? "{}" : "{\(members.count)}", kind: .punctuation)
        case .array(let elements): return token(elements.isEmpty ? "[]" : "[\(elements.count)]", kind: .punctuation)
        case .string, .number, .bool, .null: return Text(verbatim: "")
        }
    }

    private func token(_ text: String, kind: DiagnosticJSONTokenKind) -> Text {
        Text(text)
            .font(DiagnosticJSONTheme.font(for: kind))
            .foregroundColor(DiagnosticJSONTheme.color(for: kind))
    }
}
