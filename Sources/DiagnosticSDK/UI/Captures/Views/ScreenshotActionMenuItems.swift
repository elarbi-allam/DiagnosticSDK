import SwiftUI

struct ScreenshotActionMenuItems: View {
    let hasNote: Bool
    let onAction: (ScreenshotAction) -> Void

    var body: some View {
        ForEach(ScreenshotAction.allCases, id: \.self) { action in
            Button(role: action == .delete ? .destructive : nil) {
                onAction(action)
            } label: {
                Label(verbatim: action.title(hasNote: hasNote), systemImage: action.symbolName)
            }
        }
    }
}
