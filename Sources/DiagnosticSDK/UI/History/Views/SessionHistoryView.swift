import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct SessionHistoryView: View {
    @StateObject private var viewModel: SessionHistoryViewModel

    init() {
        let fileService = LiveSessionHistoryFileService()
        _viewModel = StateObject(wrappedValue: SessionHistoryViewModel(
            fileManager: SessionHistoryFileManager(fileService: fileService)
        ))
    }

    @ObservedObject private var replayManager = ReplayManager.shared
    @State private var isImportPickerPresented = false
    @State private var isClearAllConfirmationPresented = false
    @State private var isExportOptionsPresented = false
    @State private var exportTargetFile: DiagnosticTraceFileInfo?
    @State private var isSafeExportDialogPresented = false
    
    var body: some View {
        contentView
        .overlay(alignment: .bottom) {
            if viewModel.pendingDeletionFile != nil {
                DiagnosticUndoToast(message: "Session deleted", onUndo: viewModel.undoDeletion)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: viewModel.pendingDeletionFile?.id)
        .onAppear {
            viewModel.refresh()
        }
        .onDisappear(perform: viewModel.commitPendingDeletion)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            viewModel.refresh()
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                clearAllButton
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                isImportPickerPresented = true
            } label: {
                Label(verbatim: "Import trace", systemImage: "square.and.arrow.down")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .background(.ultraThinMaterial)
        }
        .fileImporter(
            isPresented: $isImportPickerPresented,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let first = urls.first {
                    viewModel.importExternalTrace(from: first)
                }
            case .failure(let error):
                viewModel.importErrorMessage = error.localizedDescription
            }
        }
        .sheet(item: $viewModel.shareItem) { item in
            DiagnosticActivityView(activityItems: [item.url])
        }
        .confirmationDialog(
            Text(verbatim: "Choose export type"),
            isPresented: $isExportOptionsPresented,
            titleVisibility: .visible
        ) {
            Button(verbatim: "Export") {
                guard let target = exportTargetFile else { return }
                viewModel.prepareShare(for: target)
                exportTargetFile = nil
            }
            Button(verbatim: "Safe Export") {
                isSafeExportDialogPresented = true
            }
            Button(verbatim: "Readable Report (Text)") {
                guard let target = exportTargetFile else { return }
                viewModel.prepareReadableReportShare(for: target, format: .plainText)
                exportTargetFile = nil
            }
            Button(verbatim: "Readable Report (HTML)") {
                guard let target = exportTargetFile else { return }
                viewModel.prepareReadableReportShare(for: target, format: .html)
                exportTargetFile = nil
            }
            Button(verbatim: "Cancel", role: .cancel) {
                exportTargetFile = nil
            }
        }
        .background(
            ZStack {
                DiagnosticPasswordPrompt(
                    isPresented: $isSafeExportDialogPresented,
                    title: "Safe Export",
                    message: "Enter a password to encrypt the exported file.",
                    placeholder: "Password",
                    confirmTitle: "Export",
                    cancelTitle: "Cancel",
                    onConfirm: { password in
                        let normalized = password.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !normalized.isEmpty else { return }
                        guard let target = exportTargetFile else { return }
                        viewModel.prepareSafeShare(for: target, password: normalized)
                        exportTargetFile = nil
                    },
                    onCancel: {
                        exportTargetFile = nil
                    }
                )
                DiagnosticPasswordPrompt(
                    isPresented: $viewModel.isReplayPasswordPromptPresented,
                    title: "Encrypted trace",
                    message: "Enter the password to activate replay for this trace.",
                    placeholder: "Password",
                    confirmTitle: "Replay",
                    cancelTitle: "Cancel",
                    onConfirm: { password in
                        viewModel.resumeReplayActivation(with: password)
                    },
                    onCancel: {
                        viewModel.cancelReplayPasswordPrompt()
                    }
                )
            }
            .frame(width: 0, height: 0)
        )
        .alert(
            Text(verbatim: "Clear all traces?"),
            isPresented: $isClearAllConfirmationPresented,
            actions: {
                Button(verbatim: "Delete All", role: .destructive) {
                    viewModel.clearAllFiles()
                }
                Button(verbatim: "Cancel", role: .cancel) {}
            },
            message: {
                Text(verbatim: "This action will permanently remove all exported and imported trace files.")
            }
        )
        .alert(
            Text(verbatim: "Import failed"),
            isPresented: Binding(
                get: { viewModel.importErrorMessage != nil },
                set: { if !$0 { viewModel.importErrorMessage = nil } }
            ),
            actions: {
                Button(verbatim: "OK", role: .cancel) {
                    viewModel.importErrorMessage = nil
                }
            },
            message: {
                Text(viewModel.importErrorMessage ?? "")
            }
        )
        .alert(
            Text(verbatim: "Delete failed"),
            isPresented: Binding(
                get: { viewModel.deleteErrorMessage != nil },
                set: { if !$0 { viewModel.deleteErrorMessage = nil } }
            ),
            actions: {
                Button(verbatim: "OK", role: .cancel) {
                    viewModel.deleteErrorMessage = nil
                }
            },
            message: {
                Text(viewModel.deleteErrorMessage ?? "")
            }
        )
        .alert(
            Text(verbatim: "Export failed"),
            isPresented: Binding(
                get: { viewModel.exportErrorMessage != nil },
                set: { if !$0 { viewModel.exportErrorMessage = nil } }
            ),
            actions: {
                Button(verbatim: "OK", role: .cancel) {
                    viewModel.exportErrorMessage = nil
                }
            },
            message: {
                Text(viewModel.exportErrorMessage ?? "")
            }
        )
        .alert(
            Text(verbatim: "Replay activation failed"),
            isPresented: Binding(
                get: { viewModel.replayErrorMessage != nil },
                set: { if !$0 { viewModel.replayErrorMessage = nil } }
            ),
            actions: {
                Button(verbatim: "OK", role: .cancel) {
                    viewModel.replayErrorMessage = nil
                }
            },
            message: {
                Text(viewModel.replayErrorMessage ?? "")
            }
        )
    }

    @ViewBuilder
    private var contentView: some View {
        if viewModel.isScanning && viewModel.files.isEmpty {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if viewModel.files.isEmpty {
            DiagnosticEmptyStateView(
                title: "No saved traces",
                systemImage: "doc.text",
                message: "Exported sessions appear under Dx_* in Documents (for example when the app backgrounds)."
            )
        } else {
            historyList
        }
    }

    private var historyList: some View {
        List {
            if replayManager.isReplaySessionRunning {
                ReplayActiveBannerSection {
                    viewModel.stopReplay()
                }
            }

            Section {
                historyFilterBar
            }
            
            if viewModel.visibleFiles.isEmpty {
                Section {
                    Text(verbatim: "No trace matches current filter.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            } else {
                ForEach(viewModel.visibleFiles) { file in
                    rowNavigation(for: file)
                }
            }
        }
        .listStyle(InsetGroupedListStyle())
    }

    private func rowNavigation(for file: DiagnosticTraceFileInfo) -> some View {
        NavigationLink {
            TraceInspectorView(file: file)
        } label: {
            SessionHistoryRow(
                file: file,
                isReplaySelected: viewModel.isReplaySelected(file)
            )
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button {
                exportTargetFile = file
                isExportOptionsPresented = true
            } label: {
                Label(verbatim: "Share", systemImage: "square.and.arrow.up")
            }
            .tint(.accentColor)

            replaySwipeButton(for: file)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                viewModel.delete(file: file)
            } label: {
                Label(verbatim: "Delete", systemImage: "trash")
            }
        }
    }
    
    @ViewBuilder
    private func replaySwipeButton(for file: DiagnosticTraceFileInfo) -> some View {
        if viewModel.isReplaySelected(file) {
            Button {
                viewModel.stopReplay()
            } label: {
                Label(verbatim: "Stop", systemImage: "stop.fill")
            }
            .tint(.red)
        } else {
            Button {
                viewModel.activateReplay(for: file)
            } label: {
                Label(verbatim: "Replay", systemImage: "play.fill")
            }
            .tint(.purple)
        }
    }

    private var clearAllButton: some View {
        Button(verbatim: "Clear All", role: .destructive) {
            isClearAllConfirmationPresented = true
        }
        .disabled(viewModel.files.isEmpty)
    }
    
    private var historyFilterBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: "Source")
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
            
            HStack(spacing: 8) {
                ForEach(sourceFilterOptions, id: \.self) { filter in
                    FilterChip(
                        title: filter.title,
                        isSelected: viewModel.sourceFilter == filter,
                        color: chipColor(for: filter)
                    ) {
                        viewModel.selectFilter(filter)
                    }
                }
            }
            .padding(6)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(.secondarySystemBackground))
            )
        }
        .padding(.vertical, 4)
    }
    
    private var sourceFilterOptions: [SessionHistorySourceFilter] {
        [.all, .thisPhone, .imported]
    }
    
    private func chipColor(for filter: SessionHistorySourceFilter) -> Color {
        switch filter {
        case .all: return .indigo
        case .thisPhone: return .blue
        case .imported: return .purple
        }
    }
}

private struct ReplayLivePill: View {
    private let replayRed = Color(red: 0.86, green: 0.16, blue: 0.22)

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(Color.white)
                .frame(width: 5, height: 5)
            Text(verbatim: "REPLAY")
                .font(.caption2.weight(.black))
                .foregroundColor(.white)
                .tracking(0.2)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(replayRed)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(replayRed.opacity(0.7), lineWidth: 0.8)
        )
    }
}

private struct ReplayActiveBannerSection: View {
    let onStop: () -> Void

    var body: some View {
        Section {
            HStack(spacing: 12) {
                ReplayLivePill()
                Text(verbatim: "Replay mode is active")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button(verbatim: "Stop", action: onStop)
                    .font(.subheadline.weight(.bold))
            }
            .padding(.vertical, 4)
        }
    }
}

private struct SessionHistoryRow: View {
    let file: DiagnosticTraceFileInfo
    let isReplaySelected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                SourceBadge(source: file.source)
                Text(file.displayFileName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.primary)
                    .lineLimit(2)
                Spacer(minLength: 0)
                if isReplaySelected {
                    ReplaySelectedSessionIndicator()
                }
            }
            
            if let summary = file.summary {
                SessionHistorySummaryLine(summary: summary)
            } else {
                Text(verbatim: file.source == .imported ? "Imported trace file" : "Recorded session trace")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            
            HStack(spacing: 6) {
                Text(
                    file.recordingDate.formatted(date: .abbreviated, time: .standard)
                )
                Text(verbatim: "·")
                    .foregroundColor(.secondary)
                Text(file.formattedByteCount)
                if let appVersion = file.summary?.appVersion {
                    Text(verbatim: "·")
                        .foregroundColor(.secondary)
                    Text(verbatim: "v\(appVersion)")
                }
            }
            .font(.caption)
            .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SessionHistorySummaryLine: View {
    private static let durationFormatter: DateComponentsFormatter = {
        var englishCalendar = Calendar(identifier: .gregorian)
        englishCalendar.locale = Locale(identifier: "en_US_POSIX")
        let formatter = DateComponentsFormatter()
        formatter.calendar = englishCalendar
        formatter.unitsStyle = .short
        formatter.allowedUnits = [.hour, .minute, .second]
        formatter.maximumUnitCount = 1
        return formatter
    }()

    let summary: DiagnosticTraceSummary

    var body: some View {
        HStack(spacing: 6) {
            Text(SessionReportCountFormatting.text(count: summary.requestCount, noun: "request"))
                .foregroundColor(.primary)
            if summary.failedRequestCount > 0 {
                Text(verbatim: "·")
                Label(SessionReportCountFormatting.text(count: summary.failedRequestCount, noun: "error"), systemImage: "exclamationmark.circle.fill")
                    .labelStyle(SessionHistoryCompactLabelStyle())
                    .foregroundColor(.red)
            }
            if summary.durationSeconds > 0, let formattedDuration = Self.durationFormatter.string(from: TimeInterval(summary.durationSeconds)) {
                Text(verbatim: "·")
                Text(formattedDuration)
            }
        }
        .font(.caption.weight(.medium))
        .foregroundColor(.secondary)
        .lineLimit(1)
    }
}

private struct SessionHistoryCompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon
            configuration.title
        }
    }
}

private struct ReplaySelectedSessionIndicator: View {
    private let replayRed = Color(red: 0.86, green: 0.16, blue: 0.22)

    var body: some View {
        ZStack {
            Circle()
                .fill(replayRed.opacity(0.16))
                .frame(width: 24, height: 24)
            Circle()
                .stroke(replayRed, lineWidth: 1.1)
                .frame(width: 24, height: 24)
            Circle()
                .fill(replayRed)
                .frame(width: 8, height: 8)
        }
        .accessibilityLabel(verbatim: "Replay session selected")
    }
}

private struct SourceBadge: View {
    let source: DiagnosticTraceSource
    
    var body: some View {
        Text(verbatim: source == .imported ? "IMPORT" : "SESSION")
            .font(.caption2.weight(.bold))
            .foregroundColor(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(color.opacity(0.14))
            )
    }
    
    private var color: Color {
        source == .imported ? .purple : .blue
    }
}

private struct FilterChip: View {
    let title: String
    let isSelected: Bool
    let color: Color
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundColor(isSelected ? .white : color)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(isSelected ? color : color.opacity(0.14))
                )
        }
        .buttonStyle(PlainButtonStyle())
    }
}
