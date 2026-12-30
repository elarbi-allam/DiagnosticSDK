import SwiftUI

struct ScreenshotSectionCard: View {
    private enum Metrics {
        static let compactPreviewCount = 3
        static let regularPreviewCount = 6
        static let padding: CGFloat = 14
        static let cornerRadius: CGFloat = 18
        static let headerControlSize: CGFloat = 44
    }

    let section: ScreenshotSection
    @ObservedObject var viewModel: CapturesViewModel

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if let screenshot = section.onlyScreenshot {
                detailRow(screenshot)
            } else {
                ScreenshotGrid(screenshots: displayedScreenshots, viewModel: viewModel)
                if hasHiddenScreenshots, !viewModel.isSelecting {
                    expansionButton
                }
            }
        }
        .padding(.horizontal, Metrics.padding)
        .padding(.top, 4)
        .padding(.bottom, Metrics.padding)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: Metrics.cornerRadius, style: .continuous)
        )
    }

    private var previewCount: Int {
        horizontalSizeClass == .regular ? Metrics.regularPreviewCount : Metrics.compactPreviewCount
    }

    private var hasHiddenScreenshots: Bool {
        section.screenshots.count > previewCount
    }

    private var displayedScreenshots: [CapturedScreenshot] {
        viewModel.isExpanded(section) ? section.screenshots : Array(section.screenshots.prefix(previewCount))
    }

    private var expansionButton: some View {
        let isExpanded = viewModel.isExpanded(section)
        return Button {
            withAnimation(.easeInOut(duration: 0.25)) { viewModel.toggleExpansion(of: section) }
        } label: {
            HStack(spacing: 6) {
                Text(verbatim: isExpanded ? "Show Less" : "Show All \(section.screenshots.count)")
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .imageScale(.small)
                    .accessibilityHidden(true)
            }
            .font(.subheadline.weight(.medium))
            .foregroundColor(.accentColor)
            .frame(maxWidth: .infinity, minHeight: Metrics.headerControlSize)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.bottom, -Metrics.padding)
    }

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: section.title)
                    .font(.headline)
                    .lineLimit(1)
                if let summary = section.summary {
                    Text(verbatim: summary)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            headerControl
        }
        .frame(minHeight: Metrics.headerControlSize)
    }

    @ViewBuilder
    private var headerControl: some View {
        if !viewModel.isSelecting {
            Menu {
                headerMenuItems
            } label: {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundColor(.secondary)
                    .frame(width: Metrics.headerControlSize, height: Metrics.headerControlSize, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(verbatim: "Actions for \(section.title)")
        } else if section.onlyScreenshot == nil {
            let isSelected = viewModel.isSelected(section)
            Button(verbatim: isSelected ? "Deselect" : "Select All") {
                viewModel.toggleSelection(of: section)
            }
            .font(.subheadline)
            .accessibilityLabel(verbatim: "\(isSelected ? "Deselect" : "Select") every screenshot of \(section.title)")
        }
    }

    @ViewBuilder
    private var headerMenuItems: some View {
        if let screenshot = section.onlyScreenshot {
            ScreenshotActionMenuItems(hasNote: screenshot.note != nil) { viewModel.perform($0, on: screenshot) }
        } else {
            Button {
                viewModel.beginSelection(of: section)
            } label: {
                Label(verbatim: "Select \(section.screenshots.count) Images", systemImage: "checkmark.circle")
            }
            Button {
                viewModel.share(section.screenshots)
            } label: {
                Label(verbatim: "Share \(section.screenshots.count) Images", systemImage: ScreenshotAction.share.symbolName)
            }
            Button(role: .destructive) {
                viewModel.delete(section.screenshots)
            } label: {
                Label(verbatim: "Delete \(section.screenshots.count) Images", systemImage: ScreenshotAction.delete.symbolName)
            }
        }
    }

    private func detailRow(_ screenshot: CapturedScreenshot) -> some View {
        ScreenshotDetailRow(
            screenshot: screenshot,
            isSelecting: viewModel.isSelecting,
            isSelected: viewModel.isSelected(screenshot),
            onTap: { viewModel.handleTap(on: screenshot) },
            onAction: { viewModel.perform($0, on: screenshot) }
        )
        .background(ScreenshotFrameReader(screenshotID: screenshot.id, isEnabled: viewModel.isSelecting))
    }
}
