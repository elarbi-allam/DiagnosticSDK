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
