import SwiftUI

extension Button where Label == Text {
    init(verbatim title: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.init(title, role: role, action: action)
    }
}

extension SwiftUI.Label where Title == Text, Icon == Image {
    init(verbatim title: String, systemImage: String) {
        self.init(title, systemImage: systemImage)
    }
}

extension Section where Parent == Text, Content: View, Footer == EmptyView {
    init(verbatim title: String, @ViewBuilder content: () -> Content) {
        self.init(title, content: content)
    }
}

extension Picker where Label == Text {
    init(verbatim title: String, selection: Binding<SelectionValue>, @ViewBuilder content: () -> Content) {
        self.init(title, selection: selection, content: content)
    }
}

extension Toggle where Label == Text {
    init(verbatim title: String, isOn: Binding<Bool>) {
        self.init(title, isOn: isOn)
    }
}

extension ProgressView where Label == Text, CurrentValueLabel == EmptyView {
    init(verbatim title: String) {
        self.init(title)
    }
}

extension TextField where Label == Text {
    init(verbatim title: String, text: Binding<String>) {
        self.init(title, text: text)
    }
}

extension View {
    func navigationBarTitle(verbatim title: String, displayMode: NavigationBarItem.TitleDisplayMode) -> some View {
        navigationBarTitle(Text(verbatim: title), displayMode: displayMode)
    }

    func accessibilityLabel(verbatim label: String) -> some View {
        accessibilityLabel(Text(verbatim: label))
    }

    func accessibilityHint(verbatim hint: String) -> some View {
        accessibilityHint(Text(verbatim: hint))
    }

    func accessibilityValue(verbatim value: String) -> some View {
        accessibilityValue(Text(verbatim: value))
    }
}
