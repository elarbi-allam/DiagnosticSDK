import SwiftUI

struct ScreenshotDetailRow: View {
    private enum Metrics {
        static let thumbnailWidth: CGFloat = 104
        static let minimumActionHeight: CGFloat = 44
        static let actionIconWidth: CGFloat = 22
        static let actionListCornerRadius: CGFloat = 12
        static let dividerInset: CGFloat = 44
    }

    private static let quickActions: [ScreenshotAction] = [.editNote, .annotate, .share]

    let screenshot: CapturedScreenshot
    let isSelecting: Bool
    let isSelected: Bool
    let onTap: () -> Void
    let onAction: (ScreenshotAction) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Button(action: onTap) {
                ScreenshotThumbnailView(screenshot: screenshot, isSelecting: isSelecting, isSelected: isSelected)
                    .frame(width: Metrics.thumbnailWidth)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(verbatim: screenshot.title)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            details
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(screenshot.capturedAt, format: .dateTime.hour().minute().second())
                .font(.subheadline.monospacedDigit())
                .foregroundColor(.secondary)
            if let note = screenshot.note {
                Text(verbatim: note)
                    .font(.subheadline)
                    .lineLimit(3)
            }
            Spacer(minLength: 0)
            if !isSelecting {
                quickActionList
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var quickActionList: some View {
        VStack(spacing: 0) {
            ForEach(Self.quickActions, id: \.self) { action in
                if action != Self.quickActions.first {
                    Divider().padding(.leading, Metrics.dividerInset)
                }
                quickActionButton(action)
            }
        }
        .background(
            Color(.tertiarySystemFill),
            in: RoundedRectangle(cornerRadius: Metrics.actionListCornerRadius, style: .continuous)
        )
    }

    private func quickActionButton(_ action: ScreenshotAction) -> some View {
        Button {
            onAction(action)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: action.symbolName)
                    .foregroundColor(.accentColor)
                    .frame(width: Metrics.actionIconWidth)
                    .accessibilityHidden(true)
                Text(verbatim: action.title(hasNote: screenshot.note != nil))
                    .foregroundColor(.primary)
                Spacer(minLength: 0)
            }
            .font(.subheadline)
            .padding(.horizontal, 12)
            .frame(minHeight: Metrics.minimumActionHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
