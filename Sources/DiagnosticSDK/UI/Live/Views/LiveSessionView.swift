import SwiftUI
import Foundation
import UIKit

struct LiveSessionView: View {
    @StateObject private var viewModel = LiveSessionViewModel()
    @State private var isExportOptionsPresented = false
    @State private var isSafeExportDialogPresented = false
    
    var body: some View {
        VStack(spacing: 0) {
            liveControlsBar
            
            Group {
                if viewModel.snapshot.screens.isEmpty {
                    DiagnosticEmptyStateView(
                        title: "No captured traffic yet",
                        systemImage: "bolt.horizontal.circle",
                        message: "Start using the app to see screens and network calls appear here."
                    )
                } else {
                    TraceListSearchBar(
                        searchText: $viewModel.searchText,
                        filters: $viewModel.filters,
                        availableHosts: viewModel.availableHosts
                    )
                    
                    List {
                        TraceSessionHeaderSection(
                            sessionTitle: "Live session",
                            sessionId: viewModel.snapshot.sessionId,
                            startedAt: viewModel.snapshot.startedAt,
                            metadata: viewModel.snapshot.metadata
                        )
                        
                        let filteredScreens = viewModel.filteredScreens
                        if filteredScreens.isEmpty && viewModel.hasActiveSearchOrFilters {
                            TraceNoMatchingRequestsSection(onReset: viewModel.resetSearchAndFilters)
                        } else {
                            ForEach(filteredScreens) { screen in
                                Section(header: TraceScreenSectionHeader(screen: screen)) {
                                    ForEach(screen.interactions.reversed()) { interaction in
                                        interactionRow(for: interaction)
                                            .id(interaction.id)
                                    }
                                }
                            }
                        }
                    }
                    .listStyle(InsetGroupedListStyle())
                }
            }
        }
        .overlay(alignment: .bottom) {
            if viewModel.isClearUndoAvailable {
                DiagnosticUndoToast(
                    message: "Session cleared",
                    systemImage: "trash",
                    onUndo: viewModel.undoClear,
                    onCommit: viewModel.commitPendingClear
                )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: viewModel.isClearUndoAvailable)
        .onDisappear(perform: viewModel.commitPendingClear)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                exportButton
            }
        }
        .confirmationDialog(Text(verbatim: "Choose export type"), isPresented: $isExportOptionsPresented, titleVisibility: .visible) {
            Button(verbatim: "Save to History") {
                viewModel.saveCurrentSessionToHistory()
            }
            Button(verbatim: "Export") {
                viewModel.exportCurrentSession()
            }
            Button(verbatim: "Safe Export") {
                isSafeExportDialogPresented = true
            }
            Button(verbatim: "Readable Report (Text)") {
                viewModel.exportReadableReport(format: .plainText)
            }
            Button(verbatim: "Readable Report (HTML)") {
                viewModel.exportReadableReport(format: .html)
            }
            Button(verbatim: "Cancel", role: .cancel) {}
        }
        .sheet(item: $viewModel.shareItem) { item in
            DiagnosticActivityView(activityItems: [item.url])
        }
        .sheet(item: $viewModel.mismatchTarget) { target in
            ReplayMismatchView(target: target)
        }
        .background(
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
                    viewModel.exportCurrentSessionSafely(password: normalized)
                },
                onCancel: {}
            )
            .frame(width: 0, height: 0)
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
            Text(verbatim: "Save to History"),
            isPresented: Binding(
                get: { viewModel.historySaveResultMessage != nil },
                set: { if !$0 { viewModel.historySaveResultMessage = nil } }
            ),
            actions: {
                Button(verbatim: "OK", role: .cancel) {
                    viewModel.historySaveResultMessage = nil
                }
            },
            message: {
                Text(viewModel.historySaveResultMessage ?? "")
            }
        )
    }
    
    @ViewBuilder
    private func interactionRow(for interaction: DiagnosticSessionSnapshot.Interaction) -> some View {
        let replaySource = viewModel.replaySource(ofInteractionID: interaction.id)
        let replayedRecordingDate = viewModel.replayedRecordingDate(ofInteractionID: interaction.id)
        if let replaySource, replaySource.opensMismatchDetails {
            Button {
                viewModel.showMismatch(ofInteractionID: interaction.id)
            } label: {
                TraceNetworkInteractionRow(interaction: interaction, replaySource: replaySource, replayedRecordingDate: replayedRecordingDate)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(verbatim: "Shows what differs from the recording")
            .comparableInteraction(viewModel.comparableReference(ofInteractionID: interaction.id))
        } else {
            NavigationLink {
                NetworkInteractionDetailView(interactionId: interaction.id)
            } label: {
                TraceNetworkInteractionRow(interaction: interaction, replaySource: replaySource, replayedRecordingDate: replayedRecordingDate)
            }
            .comparableInteraction(viewModel.comparableReference(ofInteractionID: interaction.id))
        }
    }
    
    private var liveControlsBar: some View {
        HStack(spacing: 12) {
            Label(verbatim: "Total Requests: \(viewModel.totalRequests)", systemImage: "network")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.primary)
            
            Spacer()
            
            if viewModel.isReplayDiagnosisAvailable {
                replayCounters
            }
            
            Button(verbatim: "Clear", role: .destructive) {
                viewModel.clearCurrentSession()
            }
            .font(.subheadline.weight(.semibold))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(.secondarySystemBackground))
    }
    
    private var replayCounters: some View {
        HStack(spacing: 6) {
            Label(verbatim: "\(viewModel.replayDiagnosis.count(of: .replayed))", systemImage: ReplayLiveRequestSource.replayed.symbolName)
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(ReplayLiveRequestSource.replayed.tint)
                .accessibilityLabel(verbatim: "\(viewModel.replayDiagnosis.count(of: .replayed)) served from replay")
            
            let missedCount = viewModel.replayDiagnosis.count(of: .missed)
            if missedCount > 0 {
                ReplayCounterChip(
                    symbolName: ReplayLiveRequestSource.missed.symbolName,
                    count: missedCount,
                    tint: ReplayLiveRequestSource.missed.tint,
                    isSelected: viewModel.isShowingMissedReplaysOnly,
                    action: viewModel.toggleMissedReplaysFilter
                )
                .accessibilityLabel(verbatim: "\(missedCount) not replayed")
                .accessibilityHint(verbatim: "Shows only these requests")
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: viewModel.replayDiagnosis)
    }
    
    private var exportButton: some View {
        Button {
            isExportOptionsPresented = true
        } label: {
            Image(systemName: "square.and.arrow.up")
        }
        .accessibilityLabel(verbatim: "Export current session")
    }
}
