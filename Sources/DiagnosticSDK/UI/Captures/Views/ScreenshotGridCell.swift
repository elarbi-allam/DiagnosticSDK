import SwiftUI

struct ScreenshotGridCell: View {
    let screenshot: CapturedScreenshot
    let isSelecting: Bool
    let isSelected: Bool
    var showsTitle = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ScreenshotThumbnailView(screenshot: screenshot, isSelecting: isSelecting, isSelected: isSelected)
            if showsTitle {
                Text(verbatim: screenshot.title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            Text(screenshot.capturedAt, format: .dateTime.hour().minute().second())
                .font(.caption2.monospacedDigit())
                .foregroundColor(.secondary)
            if let note = screenshot.note {
                Text(verbatim: note)
                    .font(.caption)
                    .lineLimit(2)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
