import SwiftUI

struct SessionArchiveView: View {
    private enum Metrics {
        static let minimumColumnWidth: CGFloat = 96
        static let cardCornerRadius: CGFloat = 12
        static let dividerInset: CGFloat = 56
        static let exportOverlayDelay: TimeInterval = 0.3
        static let spacing: CGFloat = 12
    }

    @Environment(\.dismiss) private var dismiss
    @StateObject private var viewModel: SessionArchiveViewModel

    init(request: SessionArchiveRequest) {
        _viewModel = StateObject(wrappedValue: SessionArchiveViewModel(request: request, library: .shared, store: .shared))
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    formatSection
                    if !viewModel.screenshots.isEmpty {
                        screenshotSection
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .safeAreaInset(edge: .bottom, spacing: 0) { shareButton }
            .navigationBarTitle(verbatim: "Share as ZIP", displayMode: .inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(verbatim: "Cancel") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
        .overlay {
            if let exportStatus = viewModel.exportStatus {
                DiagnosticExportProgressOverlay(
                    message: exportStatus.message,
                    completedFraction: exportStatus.completedFraction,
                    onCancel: viewModel.cancelExport
                )
                .transition(.asymmetric(
                    insertion: .opacity.animation(.easeInOut(duration: 0.2).delay(Metrics.exportOverlayDelay)),
                    removal: .opacity
                ))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: viewModel.isExporting)
        .background(
            DiagnosticSafeExportPrompt(isPresented: $viewModel.isPasswordPromptPresented, onExport: viewModel.share(encryptedWith:))
        )
        .sheet(item: $viewModel.shareItem) { item in
            DiagnosticActivityView(activityItems: [item.url]) {
                viewModel.markAsShared(item)
                dismiss()
            }
        }
        .fullScreenCover(item: $viewModel.viewerItem) { item in
            ScreenshotViewer(item: item, onEdit: viewModel.reloadEditedScreenshots) {
                viewModel.viewerItem = nil
            }
            .ignoresSafeArea()
        }
        .onDisappear(perform: viewModel.cancelExport)
        .alert(
            Text(verbatim: "Export failed"),
            isPresented: Binding(
                get: { viewModel.exportErrorMessage != nil },
                set: { if !$0 { viewModel.exportErrorMessage = nil } }
            ),
            actions: { Button(verbatim: "OK", role: .cancel) {} },
            message: { Text(verbatim: viewModel.exportErrorMessage ?? "") }
        )
    }

    private var formatSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: "Current session")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(SessionArchiveFormat.allCases) { format in
                    formatRow(format)
                    if format != SessionArchiveFormat.allCases.last {
                        Divider().padding(.leading, Metrics.dividerInset)
                    }
                }
            }
            .background(
                Color(.secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: Metrics.cardCornerRadius, style: .continuous)
            )
            if let encryptionNotice = viewModel.encryptionNotice {
                footnote(encryptionNotice)
            }
        }
    }

    private func formatRow(_ format: SessionArchiveFormat) -> some View {
        let isSelected = viewModel.isSelected(format)
        return Button {
            viewModel.toggle(format)
        } label: {
            HStack(spacing: Metrics.spacing) {
                Image(systemName: format.symbolName)
                    .foregroundColor(.accentColor)
                    .frame(width: 28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: format.title)
                        .foregroundColor(.primary)
                    Text(verbatim: format.explanation)
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundColor(isSelected ? .accentColor : .secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var screenshotSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(verbatim: viewModel.screenshotSelectionTitle)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(
                    verbatim: viewModel.isEveryScreenshotSelected ? "Deselect All" : "Select All",
                    action: viewModel.toggleEveryScreenshot
                )
                .font(.footnote)
            }
            footnote("Screenshots are shared as they are. Annotate one in Captures to cover sensitive data.")
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: Metrics.minimumColumnWidth), spacing: Metrics.spacing, alignment: .top)],
                spacing: Metrics.spacing
            ) {
                ForEach(viewModel.screenshots, content: screenshotCell)
            }
        }
    }

    private func screenshotCell(_ screenshot: CapturedScreenshot) -> some View {
        Button {
            viewModel.toggle(screenshot)
        } label: {
            ScreenshotGridCell(
                screenshot: screenshot,
                isSelecting: true,
                isSelected: viewModel.isSelected(screenshot),
                showsTitle: true
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                viewModel.open(screenshot)
            } label: {
                Label(verbatim: ScreenshotAction.open.title(hasNote: false), systemImage: ScreenshotAction.open.symbolName)
            }
        }
    }

    private func footnote(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.footnote)
            .foregroundColor(.secondary)
    }

    private var shareButton: some View {
        Button(action: viewModel.share) {
            Label(verbatim: "Share ZIP", systemImage: "square.and.arrow.up")
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(!viewModel.canShare)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
    }
}
