import SwiftUI

struct ScreenshotSelectionMark: View {
    let isSelected: Bool

    var body: some View {
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .font(.title3)
            .foregroundStyle(isSelected ? Color.white : Color.secondary, isSelected ? Color.accentColor : Color.clear)
            .background(Circle().fill(Color(.systemBackground).opacity(isSelected ? 0 : 0.7)))
            .accessibilityHidden(true)
    }
}
