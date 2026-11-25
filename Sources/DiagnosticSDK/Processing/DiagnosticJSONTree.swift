import Foundation

struct DiagnosticJSONTreeRow: Identifiable, Equatable {
    enum Label: Equatable {
        case root
        case key(String)
        case index(Int)
    }

    let path: DiagnosticJSONPath
    let label: Label
    let depth: Int
    let value: DiagnosticJSONValue
    let isExpanded: Bool

    var id: DiagnosticJSONPath { path }

    var isExpandable: Bool {
        (value.childCount ?? 0) > 0
    }
}

enum DiagnosticJSONTree {
    static let initiallyExpandedDepth = 2

    static func initiallyExpandedPaths(of root: DiagnosticJSONValue) -> Set<DiagnosticJSONPath> {
        var expandedPaths: Set<DiagnosticJSONPath> = []
        collectContainerPaths(of: root, at: .root, depth: 0, into: &expandedPaths)
        return expandedPaths
    }

    static func rows(of root: DiagnosticJSONValue, expandedPaths: Set<DiagnosticJSONPath>) -> [DiagnosticJSONTreeRow] {
        var rows: [DiagnosticJSONTreeRow] = []
        appendRows(of: root, label: .root, path: .root, depth: 0, expandedPaths: expandedPaths, to: &rows)
        return rows
    }

    private static func collectContainerPaths(
        of value: DiagnosticJSONValue,
        at path: DiagnosticJSONPath,
        depth: Int,
        into expandedPaths: inout Set<DiagnosticJSONPath>
    ) {
        guard depth < initiallyExpandedDepth, (value.childCount ?? 0) > 0 else { return }
        expandedPaths.insert(path)
        for child in DiagnosticJSONPrinter.childEntries(of: value, at: path) {
            collectContainerPaths(of: child.value, at: child.path, depth: depth + 1, into: &expandedPaths)
        }
    }

    private static func appendRows(
        of value: DiagnosticJSONValue,
        label: DiagnosticJSONTreeRow.Label,
        path: DiagnosticJSONPath,
        depth: Int,
        expandedPaths: Set<DiagnosticJSONPath>,
        to rows: inout [DiagnosticJSONTreeRow]
    ) {
        let isExpanded = expandedPaths.contains(path) && (value.childCount ?? 0) > 0
        rows.append(DiagnosticJSONTreeRow(path: path, label: label, depth: depth, value: value, isExpanded: isExpanded))
        guard isExpanded else { return }
        for child in DiagnosticJSONPrinter.childEntries(of: value, at: path) {
            let childLabel: DiagnosticJSONTreeRow.Label
            switch child.path.components.last {
            case .key(let key): childLabel = .key(key)
            case .index(let index): childLabel = .index(index)
            case nil: childLabel = .root
            }
            appendRows(of: child.value, label: childLabel, path: child.path, depth: depth + 1, expandedPaths: expandedPaths, to: &rows)
        }
    }
}
