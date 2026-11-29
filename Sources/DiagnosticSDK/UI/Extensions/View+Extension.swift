import SwiftUI

extension View {
    func fullScreenSheetActions(
        copying copiedText: String,
        copyAccessibilityLabel: String,
        onSearch: (() -> Void)? = nil,
        onDone: @escaping () -> Void
    ) -> some View {
        modifier(FullScreenSheetActionsModifier(
            copiedText: copiedText,
            copyAccessibilityLabel: copyAccessibilityLabel,
            onSearch: onSearch,
            onDone: onDone
        ))
    }
    
    @ViewBuilder
    func `if`<Content: View>(_ condition: Bool, transform: (Self) -> Content) -> some View {
        if condition {
            transform(self)
        } else {
            self
        }
    }
}
