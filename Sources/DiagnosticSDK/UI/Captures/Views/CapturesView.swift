import SwiftUI

struct CapturesView: View {
    @StateObject private var viewModel: CapturesViewModel

    @State private var screenshotFrames: [CapturedScreenshot.ID: CGRect] = [:]

    private let actionRequest: ScreenshotActionRequest?

    init(actionRequest: ScreenshotActionRequest?) {
        self.actionRequest = actionRequest
        _viewModel = StateObject(wrappedValue: CapturesViewModel(
            library: .shared,
            activation: .shared,
            actionRequest: actionRequest
        ))
    }

    var body: some View {
        content
            .task { await viewModel.load() }
            .onChange(of: actionRequest, perform: viewModel.receive)
            .onDisappear(perform: viewModel.commitPendingDeletion)
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarLeading) {
                    selectionToolbar
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if viewModel.isSelecting {
                    selectionActions
                }
            }
            .overlay(alignment: .bottom) {
                if !viewModel.pendingDeletion.isEmpty {
                    DiagnosticUndoToast(
                        message: viewModel.deletionMessage,
                        systemImage: "trash",
                        onUndo: viewModel.undoDeletion,
                        onCommit: viewModel.commitPendingDeletion
                    )
                    .id(viewModel.pendingDeletion.first?.id)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: viewModel.pendingDeletion)
            .animation(.easeInOut(duration: 0.2), value: viewModel.isSelecting)
            .sheet(item: $viewModel.shareItem) { item in
                DiagnosticActivityView(activityItems: item.fileURLs) { viewModel.markAsShared(item) }
            }
            .sheet(item: $viewModel.noteTarget) { screenshot in
                ScreenshotNoteView(screenshot: screenshot) { viewModel.saveNote($0, on: screenshot) }
            }
            .sheet(item: $viewModel.archiveRequest) { request in
                SessionArchiveView(request: request)
            }
            .fullScreenCover(item: $viewModel.viewerItem) { item in
                ScreenshotViewer(item: item, onEdit: viewModel.reloadEditedScreenshots) {
                    viewModel.viewerItem = nil
                }
                .ignoresSafeArea()
            }
            .fullScreenCover(item: $viewModel.annotationTarget) { screenshot in
                ScreenshotAnnotationView(
                    screenshot: screenshot,
                    onSave: { viewModel.saveAnnotatedImage($0, of: screenshot) },
                    onClose: { viewModel.annotationTarget = nil }
                )
                .ignoresSafeArea()
            }
            .alert(
                Text(verbatim: viewModel.failure?.title ?? ""),
                isPresented: Binding(
                    get: { viewModel.failure != nil },
                    set: { if !$0 { viewModel.failure = nil } }
                ),
                actions: { Button(verbatim: "OK", role: .cancel) {} },
                message: { Text(verbatim: viewModel.failure?.message ?? "") }
            )
    }

    private var content: some View {
        VStack(spacing: 0) {
            activationBar
            screenshotContent
        }
    }

    private var activationBar: some View {
        Toggle(isOn: Binding(get: { viewModel.isCaptureActive }, set: viewModel.setCaptureActive)) {
            Label(verbatim: "Screenshots", systemImage: "camera.fill")
                .font(.subheadline.weight(.semibold))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemBackground))
        .confirmationDialog(
            Text(verbatim: "Turn off screenshots?"),
            isPresented: $viewModel.isDeactivationConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button(verbatim: "Turn Off and Delete", role: .destructive, action: viewModel.deactivateCapture)
            Button(verbatim: "Cancel", role: .cancel) {}
        } message: {
            Text(verbatim: viewModel.deactivationMessage)
        }
    }

    @ViewBuilder
    private var screenshotContent: some View {
        if !viewModel.isCaptureActive {
            DiagnosticEmptyStateView(
                title: "Screenshots are off",
                systemImage: "camera.viewfinder",
                message: "Turn them on to show the camera button over your app."
            )
        } else if !viewModel.visibleScreenshots.isEmpty {
            screenshotList
        } else if viewModel.hasLoadedScreenshots {
            DiagnosticEmptyStateView(
                title: "No screenshots yet",
                systemImage: "camera.viewfinder",
                message: "Tap the camera button over your app. Screenshots stay here until the app closes: share the ones you need before."
            )
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var screenshotList: some View {
        ScrollView {
            arrangementPicker
            arrangedScreenshots
            .coordinateSpace(name: ScreenshotFrameReader.coordinateSpace)
            .background(slideGesture)
            .onPreferenceChange(ScreenshotFramesPreferenceKey.self) { screenshotFrames = $0 }
            .padding(.horizontal, 16)

            VStack(spacing: 4) {
                Text(verbatim: viewModel.summary)
                Text(verbatim: "Deleted when the app restarts")
            }
            .font(.footnote)
            .foregroundColor(.secondary)
            .padding(.vertical, 16)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
    }

    private var arrangementPicker: some View {
        Picker(verbatim: "Arrange screenshots", selection: $viewModel.arrangement.animation(.easeInOut(duration: 0.2))) {
            ForEach(ScreenshotArrangement.allCases) { arrangement in
                Text(verbatim: arrangement.title).tag(arrangement)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var arrangedScreenshots: some View {
        switch viewModel.arrangement {
        case .byScreen:
            LazyVStack(spacing: 16) {
                ForEach(viewModel.sections) { section in
                    ScreenshotSectionCard(section: section, viewModel: viewModel)
                }
            }
        case .byTime:
            ScreenshotGrid(screenshots: viewModel.visibleScreenshots, showsScreenNames: true, viewModel: viewModel)
        }
    }

    private var slideGesture: some View {
        ScreenshotSlideGestureView(
            isEnabled: viewModel.isSelecting,
            onBegin: { screenshotID(at: $0).map(viewModel.beginSlideSelection) },
            onMove: { screenshotID(at: $0).map(viewModel.extendSlideSelection) },
            onEnd: viewModel.endSlideSelection
        )
    }

    private func screenshotID(at location: CGPoint) -> CapturedScreenshot.ID? {
        screenshotFrames.first { $0.value.contains(location) }?.key
    }

    @ViewBuilder
    private var selectionToolbar: some View {
        if viewModel.isSelecting {
            Button(verbatim: "Cancel", action: viewModel.endSelection)
            Button(verbatim: viewModel.isEverythingSelected ? "Deselect All" : "Select All", action: viewModel.toggleSelectAll)
        } else if !viewModel.visibleScreenshots.isEmpty {
            Button(action: viewModel.shareArchive) {
                Image(systemName: "square.and.arrow.up")
            }
            .accessibilityLabel(verbatim: "Share as ZIP")
            Button(verbatim: "Select", action: viewModel.beginSelection)
        }
    }

    private var selectionActions: some View {
        let selectedCount = viewModel.selectedScreenshots.count
        return HStack(spacing: 12) {
            Button(role: .destructive, action: viewModel.deleteSelection) {
                Image(systemName: "trash")
                    .frame(minWidth: 24)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel(verbatim: "Delete the selected screenshots")

            Menu {
                Button(action: viewModel.shareSelection) {
                    Label(verbatim: "Images Only", systemImage: "photo.on.rectangle")
                }
                Button(action: viewModel.shareArchive) {
                    Label(verbatim: "ZIP with Session", systemImage: "doc.zipper")
                }
            } label: {
                Label(verbatim: selectedCount == 0 ? "Share" : "Share (\(selectedCount))", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
        .font(.subheadline.weight(.semibold))
        .controlSize(.large)
        .disabled(selectedCount == 0)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
