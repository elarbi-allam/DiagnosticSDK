import Foundation

extension DiagnosticJSONValue {

    func value(at path: DiagnosticJSONPath) -> DiagnosticJSONValue? {
        path.components.reduce(Optional(self)) { value, component in
            value.flatMap { $0.child(at: component) }
        }
    }

    func replacingValue(at path: DiagnosticJSONPath, with newValue: DiagnosticJSONValue) -> DiagnosticJSONValue {
        updatingValue(at: path.components[...]) { _ in newValue }
    }

    func removingValue(at path: DiagnosticJSONPath) -> DiagnosticJSONValue {
        guard let removedComponent = path.components.last else { return self }
        let parentPath = DiagnosticJSONPath(components: Array(path.components.dropLast()))
        return updatingValue(at: parentPath.components[...]) { parent in
            parent?.removingChild(at: removedComponent)
        }
    }

    func renamingKey(at path: DiagnosticJSONPath, to newKey: String) -> DiagnosticJSONValue {
        guard case .key(let currentKey)? = path.components.last, currentKey != newKey else { return self }
        let parentPath = DiagnosticJSONPath(components: Array(path.components.dropLast()))
        return updatingValue(at: parentPath.components[...]) { parent in
            guard case .object(let members)? = parent, !members.contains(where: { $0.key == newKey }) else { return parent }
            return .object(members.map { $0.key == currentKey ? DiagnosticJSONMember(key: newKey, value: $0.value) : $0 })
        }
    }

    func insertingMember(_ member: DiagnosticJSONMember, intoObjectAt path: DiagnosticJSONPath) -> DiagnosticJSONValue {
        updatingValue(at: path.components[...]) { container in
            guard case .object(let members)? = container, !members.contains(where: { $0.key == member.key }) else { return container }
            return .object(members + [member])
        }
    }

    func appendingElement(_ element: DiagnosticJSONValue, toArrayAt path: DiagnosticJSONPath) -> DiagnosticJSONValue {
        updatingValue(at: path.components[...]) { container in
            guard case .array(let elements)? = container else { return container }
            return .array(elements + [element])
        }
    }

    func availableMemberKey(basedOn baseKey: String, inObjectAt path: DiagnosticJSONPath) -> String {
        guard case .object(let members)? = value(at: path) else { return baseKey }
        let existingKeys = Set(members.map(\.key))
        guard existingKeys.contains(baseKey) else { return baseKey }
        return (2...).lazy.map { "\(baseKey)\($0)" }.first { !existingKeys.contains($0) } ?? baseKey
    }

    func replacingScalar(withEditedText editedText: String) -> DiagnosticJSONValue? {
        switch self {
        case .string:
            return .string(editedText)
        case .number:
            let trimmedText = editedText.trimmingCharacters(in: .whitespaces)
            return Double(trimmedText) == nil ? nil : .number(trimmedText)
        case .bool, .null:
            return Self.inferredScalar(fromEditedText: editedText)
        case .object, .array:
            return nil
        }
    }

    var editableText: String? {
        switch self {
        case .string(let text): return text
        case .number(let number): return number
        case .bool(let flag): return flag ? "true" : "false"
        case .null: return "null"
        case .object, .array: return nil
        }
    }

    private static func inferredScalar(fromEditedText editedText: String) -> DiagnosticJSONValue {
        let trimmedText = editedText.trimmingCharacters(in: .whitespaces)
        switch trimmedText {
        case "true": return .bool(true)
        case "false": return .bool(false)
        case "null": return .null
        default: return Double(trimmedText) == nil ? .string(editedText) : .number(trimmedText)
        }
    }

    private func child(at component: DiagnosticJSONPath.Component) -> DiagnosticJSONValue? {
        switch (self, component) {
        case (.object(let members), .key(let key)):
            return members.first { $0.key == key }?.value
        case (.array(let elements), .index(let index)):
            return elements.indices.contains(index) ? elements[index] : nil
        default:
            return nil
        }
    }

    private func updatingValue(
        at components: ArraySlice<DiagnosticJSONPath.Component>,
        _ update: (DiagnosticJSONValue?) -> DiagnosticJSONValue?
    ) -> DiagnosticJSONValue {
        guard let component = components.first else { return update(self) ?? self }
        let remainingComponents = components.dropFirst()
        switch (self, component) {
        case (.object(let members), .key(let key)):
            return .object(members.map { member in
                guard member.key == key else { return member }
                return DiagnosticJSONMember(key: key, value: member.value.updatingValue(at: remainingComponents, update))
            })
        case (.array(let elements), .index(let index)) where elements.indices.contains(index):
            var updatedElements = elements
            updatedElements[index] = elements[index].updatingValue(at: remainingComponents, update)
            return .array(updatedElements)
        default:
            return self
        }
    }

    private func removingChild(at component: DiagnosticJSONPath.Component) -> DiagnosticJSONValue {
        switch (self, component) {
        case (.object(let members), .key(let key)):
            return .object(members.filter { $0.key != key })
        case (.array(let elements), .index(let index)) where elements.indices.contains(index):
            var remainingElements = elements
            remainingElements.remove(at: index)
            return .array(remainingElements)
        default:
            return self
        }
    }
}
