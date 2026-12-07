import Foundation

enum ReplayJSONEditingTarget: Equatable {
    case value(DiagnosticJSONPath)
    case key(DiagnosticJSONPath)
}

struct ReplayEditableTree: Equatable {
    private static let newMemberKey = "newField"

    private(set) var value: DiagnosticJSONValue {
        didSet { rows = DiagnosticJSONTree.rows(of: value, expandedPaths: expandedPaths) }
    }
    private(set) var expandedPaths: Set<DiagnosticJSONPath> {
        didSet { rows = DiagnosticJSONTree.rows(of: value, expandedPaths: expandedPaths) }
    }
    private(set) var rows: [DiagnosticJSONTreeRow]
    private(set) var editingTarget: ReplayJSONEditingTarget?
    let originalValue: DiagnosticJSONValue?
    let allowsTypeChanges: Bool

    init(value: DiagnosticJSONValue, originalValue: DiagnosticJSONValue?, allowsTypeChanges: Bool, startsCollapsed: Bool = false) {
        self.value = value
        self.originalValue = originalValue
        self.allowsTypeChanges = allowsTypeChanges
        let initiallyExpandedPaths = DiagnosticJSONTree.initiallyExpandedPaths(of: value).union([.root])
        let expandedPaths = startsCollapsed ? initiallyExpandedPaths.subtracting([.root]) : initiallyExpandedPaths
        self.expandedPaths = expandedPaths
        self.rows = DiagnosticJSONTree.rows(of: value, expandedPaths: expandedPaths)
    }

    func isModified(_ row: DiagnosticJSONTreeRow) -> Bool {
        originalValue?.value(at: row.path) != row.value
    }

    mutating func handleTap(on row: DiagnosticJSONTreeRow) {
        if row.isExpandable {
            toggleExpansion(of: row.path)
        } else if row.value.editableText != nil {
            editingTarget = .value(row.path)
        }
    }

    mutating func beginEditingValue(at path: DiagnosticJSONPath) {
        editingTarget = .value(path)
    }

    mutating func beginRenamingKey(at path: DiagnosticJSONPath) {
        editingTarget = .key(path)
    }

    mutating func endEditing() {
        editingTarget = nil
    }

    mutating func commitEditedValueText(_ editedText: String, at path: DiagnosticJSONPath) {
        editingTarget = nil
        guard let editedValue = value.value(at: path)?.replacingScalar(withEditedText: editedText) else { return }
        replaceValue(at: path, with: editedValue)
    }

    mutating func commitRenamedKey(_ newKey: String, at path: DiagnosticJSONPath) {
        editingTarget = nil
        let trimmedKey = newKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { return }
        value = value.renamingKey(at: path, to: trimmedKey)
    }

    mutating func addMember(toObjectAt path: DiagnosticJSONPath) {
        let memberKey = value.availableMemberKey(basedOn: Self.newMemberKey, inObjectAt: path)
        value = value.insertingMember(DiagnosticJSONMember(key: memberKey, value: .string("")), intoObjectAt: path)
        expandedPaths.insert(path)
        editingTarget = .key(path.appending(.key(memberKey)))
    }

    mutating func appendElement(toArrayAt path: DiagnosticJSONPath) {
        guard case .array(let elements)? = value.value(at: path) else { return }
        value = value.appendingElement(.string(""), toArrayAt: path)
        expandedPaths.insert(path)
        editingTarget = .value(path.appending(.index(elements.count)))
    }

    mutating func toggleExpansion(of path: DiagnosticJSONPath) {
        if expandedPaths.contains(path) {
            expandedPaths.remove(path)
        } else {
            expandedPaths.insert(path)
        }
    }

    mutating func replaceValue(at path: DiagnosticJSONPath, with newValue: DiagnosticJSONValue) {
        guard value.value(at: path) != newValue else { return }
        value = value.replacingValue(at: path, with: newValue)
    }

    mutating func removeValue(at path: DiagnosticJSONPath) {
        editingTarget = nil
        value = value.removingValue(at: path)
    }
}
