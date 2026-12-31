import SwiftUI
import Foundation
import UIKit

struct LiveSessionView: View {
    @StateObject private var viewModel = LiveSessionViewModel()
    @State private var isExportOptionsPresented = false
    @State private var isSafeExportDialogPresented = false
    @State private var isAboutPresented = false
    
    var body: some View {
        VStack(spacing: 0) {
            liveControlsBar

            if viewModel.isReplayDiagnosisAvailable, viewModel.almostReplayedCount > 0 {
                ReplayAlmostReplayedBanner(count: viewModel.almostReplayedCount, onFix: viewModel.fixAlmostReplayedRequests)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(ReplayLiveRequestSource.missed.tint.opacity(0.1))
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            
            Group {
                if !viewModel.hasLoadedSnapshot {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if viewModel.snapshot.screens.isEmpty {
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
                            snapshot: viewModel.snapshot
                        )

                        if viewModel.isTipsCardVisible {
                            Section {
                                DiagnosticTipsCard(onDismiss: viewModel.dismissTips)
                            }
                        }

                        if let discardedBodiesMessage = viewModel.discardedBodiesMessage {
                            Section {
                                Label(discardedBodiesMessage, systemImage: "memorychip")
                                    .font(.footnote)
                                    .foregroundStyle(Color.diagnosticWarningText)
                            }
                        }
                        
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
        .overlay {
            if viewModel.isExporting {
                DiagnosticExportProgressOverlay()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: viewModel.isExporting)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: viewModel.almostReplayedCount > 0)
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
            ToolbarItemGroup(placement: .navigationBarLeading) {
                exportButton
                aboutButton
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
            Button(verbatim: "ZIP Archive", action: viewModel.shareArchive)
            Button(verbatim: "Cancel", role: .cancel) {}
        }
        .sheet(item: $viewModel.shareItem) { item in
            DiagnosticActivityView(activityItems: [item.url])
        }
        .sheet(isPresented: $isAboutPresented) {
            AboutView()
        }
        .sheet(item: $viewModel.archiveRequest) { request in
            SessionArchiveView(request: request)
        }
        .sheet(item: $viewModel.mismatchTarget) { target in
            ReplayMismatchView(target: target)
        }
        .background(
            DiagnosticSafeExportPrompt(isPresented: $isSafeExportDialogPresented) { password in
                viewModel.exportCurrentSessionSafely(password: password)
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
                NetworkInteractionPagedDetailView(
                    interactionIDs: { viewModel.filteredScreens.displayedInteractionIDs },
                    initialInteractionID: interaction.id
                ) { interactionID in
                    NetworkInteractionDetailView(interactionId: interactionID)
                }
            } label: {
                TraceNetworkInteractionRow(interaction: interaction, replaySource: replaySource, replayedRecordingDate: replayedRecordingDate)
            }
            .comparableInteraction(viewModel.comparableReference(ofInteractionID: interaction.id))
        }
    }
    
    private var aboutButton: some View {
        Button {
            isAboutPresented = true
        } label: {
            Image(systemName: "info.circle")
        }
        .accessibilityLabel(verbatim: "About DiagnosticSDK")
    }

    private var liveControlsBar: some View {
        HStack(spacing: 12) {
            Label(verbatim: viewModel.requestCountTitle, systemImage: "network")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            
            Spacer(minLength: 0)
            
            if viewModel.isReplayDiagnosisAvailable {
                replayCounters
                    .fixedSize()
            }
            
            Button(verbatim: "Clear", role: .destructive) {
                viewModel.clearCurrentSession()
            }
            .font(.subheadline.weight(.semibold))
            .disabled(viewModel.totalRequests == 0)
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
        .disabled(viewModel.isExporting)
        .accessibilityLabel(verbatim: "Export current session")
    }
}

private struct DiagnosticTipsCard: View {
    let onDismiss: () -> Void

    private let tips: [(symbolName: String, text: String)] = [
        ("hand.tap", "Touch and hold a request to compare it with another one."),
        ("clock.arrow.circlepath", "Swipe or touch and hold a session in History to share or replay it."),
        ("pencil", "Swipe or touch and hold a recording in Replay to edit its response.")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: "Tips")
                .font(.subheadline.weight(.semibold))
            ForEach(tips, id: \.text) { tip in
                Label {
                    Text(verbatim: tip.text)
                        .font(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: tip.symbolName)
                        .foregroundStyle(Color.accentColor)
                }
            }
            Button(action: onDismiss) {
                Text(verbatim: "Got it")
                    .font(.footnote.weight(.semibold))
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 4)
    }
}
