import SwiftUI

struct ScreenshotGrid: View {
    private enum Metrics {
        static let minimumColumnWidth: CGFloat = 96
        static let columnSpacing: CGFloat = 10
        static let rowSpacing: CGFloat = 14
    }

    let screenshots: [CapturedScreenshot]
    var showsScreenNames = false
    @ObservedObject var viewModel: CapturesViewModel

    var body: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: Metrics.minimumColumnWidth), spacing: Metrics.columnSpacing, alignment: .top)],
            alignment: .leading,
            spacing: Metrics.rowSpacing
        ) {
            ForEach(screenshots, content: cell)
        }
    }

    private func cell(_ screenshot: CapturedScreenshot) -> some View {
        Button {
            viewModel.handleTap(on: screenshot)
        } label: {
            ScreenshotGridCell(
                screenshot: screenshot,
                isSelecting: viewModel.isSelecting,
                isSelected: viewModel.isSelected(screenshot),
                showsTitle: showsScreenNames
            )
        }
        .buttonStyle(.plain)
        .background(ScreenshotFrameReader(screenshotID: screenshot.id, isEnabled: viewModel.isSelecting))
        .contextMenu {
            if !viewModel.isSelecting {
                ScreenshotActionMenuItems(hasNote: screenshot.note != nil) { viewModel.perform($0, on: screenshot) }
            }
        }
    }
}
