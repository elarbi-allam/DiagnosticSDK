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
    static let fullyExpandedNodeLimit = 300
    static let longValueCharacterThreshold = 240

    static func initiallyExpandedPaths(of root: DiagnosticJSONValue) -> Set<DiagnosticJSONPath> {
        let expandsEveryLevel = nodeCount(of: root, stoppingAfter: fullyExpandedNodeLimit) <= fullyExpandedNodeLimit
        var expandedPaths: Set<DiagnosticJSONPath> = []
        collectContainerPaths(
            of: root,
            at: .root,
            depth: 0,
            maximumDepth: expandsEveryLevel ? .max : initiallyExpandedDepth,
            into: &expandedPaths
        )
        return expandedPaths
    }

    static func isLongValue(_ value: DiagnosticJSONValue) -> Bool {
        (DiagnosticJSONPrinter.scalarToken(of: value)?.text.count ?? 0) > longValueCharacterThreshold
    }

    private static func nodeCount(of value: DiagnosticJSONValue, stoppingAfter limit: Int) -> Int {
        var count = 1
        for child in DiagnosticJSONPrinter.childEntries(of: value, at: .root) where count <= limit {
            count += nodeCount(of: child.value, stoppingAfter: limit - count)
        }
        return count
    }

    static func rows(of root: DiagnosticJSONValue, expandedPaths: Set<DiagnosticJSONPath>) -> [DiagnosticJSONTreeRow] {
        var rows: [DiagnosticJSONTreeRow] = []
        appendRows(of: root, label: .root, path: .root, depth: 0, expandedPaths: expandedPaths, to: &rows)
        return rows
    }

    static func rows(
        afterTogglingRowAt toggledPath: DiagnosticJSONPath,
        in currentRows: [DiagnosticJSONTreeRow],
        expandedPaths: Set<DiagnosticJSONPath>
    ) -> [DiagnosticJSONTreeRow]? {
        guard let toggledRowIndex = currentRows.firstIndex(where: { $0.path == toggledPath }) else { return nil }
        let toggledRow = currentRows[toggledRowIndex]
        let subtreeEndIndex = currentRows[(toggledRowIndex + 1)...].firstIndex { $0.depth <= toggledRow.depth } ?? currentRows.endIndex
        var subtreeRows: [DiagnosticJSONTreeRow] = []
        appendRows(
            of: toggledRow.value,
            label: toggledRow.label,
            path: toggledRow.path,
            depth: toggledRow.depth,
            expandedPaths: expandedPaths,
            to: &subtreeRows
        )
        var updatedRows = currentRows
        updatedRows.replaceSubrange(toggledRowIndex..<subtreeEndIndex, with: subtreeRows)
        return updatedRows
    }

    private static func collectContainerPaths(
        of value: DiagnosticJSONValue,
        at path: DiagnosticJSONPath,
        depth: Int,
        maximumDepth: Int,
        into expandedPaths: inout Set<DiagnosticJSONPath>
    ) {
        guard depth < maximumDepth, (value.childCount ?? 0) > 0 else { return }
        expandedPaths.insert(path)
        for child in DiagnosticJSONPrinter.childEntries(of: value, at: path) {
            collectContainerPaths(of: child.value, at: child.path, depth: depth + 1, maximumDepth: maximumDepth, into: &expandedPaths)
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
