import SwiftUI

struct ScreenshotThumbnailView: View {
    private enum ThumbnailState {
        case loading
        case loaded(UIImage)
        case unreadable
    }

    private static let cornerRadius: CGFloat = 10
    private static let maximumPixelSize = 720
    private static let portraitScreenRatio: CGFloat = {
        let screenSize = UIScreen.main.bounds.size
        return min(screenSize.width, screenSize.height) / max(screenSize.width, screenSize.height)
    }()

    let screenshot: CapturedScreenshot
    let isSelecting: Bool
    let isSelected: Bool

    @State private var thumbnailState = ThumbnailState.loading

    var body: some View {
        Color(.tertiarySystemFill)
            .aspectRatio(Self.portraitScreenRatio, contentMode: .fit)
            .overlay { thumbnail }
            .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor : Color.primary.opacity(0.15), lineWidth: isSelected ? 3 : 0.5)
            }
            .overlay(alignment: .topTrailing) {
                if screenshot.isShared {
                    sharedMark
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if isSelecting {
                    ScreenshotSelectionMark(isSelected: isSelected)
                        .padding(6)
                }
            }
            .task(id: screenshot.contentModifiedAt) { await loadThumbnail() }
    }

    @ViewBuilder
    private var thumbnail: some View {
        switch thumbnailState {
        case .loading:
            EmptyView()
        case .loaded(let image):
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .accessibilityHidden(true)
                .transition(.opacity)
        case .unreadable:
            Image(systemName: "exclamationmark.triangle")
                .font(.title3)
                .foregroundColor(.secondary)
                .accessibilityLabel(verbatim: "Unreadable image")
        }
    }

    private var sharedMark: some View {
        Image(systemName: "paperplane.fill")
            .font(.caption2)
            .foregroundColor(.white)
            .padding(5)
            .background(Circle().fill(Color.green))
            .padding(6)
            .accessibilityLabel(verbatim: "Shared")
    }

    private func loadThumbnail() async {
        let image = await ScreenshotThumbnailLoader.shared.thumbnail(
            for: screenshot,
            maximumPixelSize: Self.maximumPixelSize
        )
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.15)) {
            thumbnailState = image.map(ThumbnailState.loaded) ?? .unreadable
        }
    }
}
