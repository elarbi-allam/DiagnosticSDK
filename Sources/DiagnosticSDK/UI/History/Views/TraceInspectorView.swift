import SwiftUI

/// Static inspector for a saved diagnostic JSON file (not a live session replay).
struct TraceInspectorView: View {
    let file: DiagnosticTraceFileInfo
    
    @StateObject private var viewModel: TraceInspectorViewModel
    @State private var isPasswordPromptPresented = false
    
    init(file: DiagnosticTraceFileInfo) {
        self.file = file
        _viewModel = StateObject(wrappedValue: TraceInspectorViewModel(fileURL: file.url))
    }
    
    var body: some View {
        VStack(spacing: 0) {
            if let snapshot = viewModel.snapshot {
                historySummaryBar
                if !snapshot.screens.isEmpty {
                    TraceListSearchBar(
                        searchText: $viewModel.searchText,
                        filters: $viewModel.filters,
                        availableHosts: viewModel.availableHosts
                    )
                }
            }
            
            Group {
                if viewModel.isLoading && viewModel.snapshot == nil {
                    ProgressView(verbatim: "Loading trace…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let message = viewModel.errorMessage {
                    DiagnosticEmptyStateView(
                        title: "Could not open trace",
                        systemImage: "exclamationmark.triangle",
                        message: message
                    )
                } else if let snapshot = viewModel.snapshot, snapshot.screens.isEmpty {
                    DiagnosticEmptyStateView(
                        title: "Empty trace",
                        systemImage: "doc.text",
                        message: "This file contains no screen or network data."
                    )
                } else if viewModel.snapshot != nil {
                    traceList
                } else {
                    DiagnosticEmptyStateView(
                        title: "No data",
                        systemImage: "doc.text",
                        message: "Unable to load this trace."
                    )
                }
            }
        }
        .navigationBarTitle(file.displayFileName, displayMode: .inline)
        .onAppear {
            viewModel.loadIfNeeded()
        }
        .onChange(of: viewModel.passwordPromptRequestID) { requestID in
            guard requestID > 0 else { return }
            isPasswordPromptPresented = true
        }
        .background(
            DiagnosticPasswordPrompt(
                isPresented: $isPasswordPromptPresented,
                title: "Encrypted trace",
                message: viewModel.passwordPromptMessage,
                placeholder: "Password",
                confirmTitle: "Unlock",
                cancelTitle: "Cancel",
                onConfirm: { password in
                    let normalized = password.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !normalized.isEmpty else { return }
                    viewModel.unlockEncryptedTrace(password: normalized)
                },
                onCancel: {
                    viewModel.cancelUnlock()
                }
            )
            .frame(width: 0, height: 0)
        )
    }
    
    private var historySummaryBar: some View {
        HStack(spacing: 12) {
            Label(verbatim: viewModel.requestCountTitle, systemImage: "network")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.primary)
            
            if viewModel.isViewingDecryptedSafeTrace {
                Image(systemName: "lock.shield.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.indigo)
                    .padding(7)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.indigo.opacity(0.14))
                    )
            }
            
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(.secondarySystemBackground))
    }
    
    @ViewBuilder
    private var traceList: some View {
        if let snapshot = viewModel.snapshot {
            List {
                TraceSessionHeaderSection(
                    sessionTitle: "Recorded trace",
                    sessionId: snapshot.sessionId,
                    startedAt: snapshot.startedAt,
                    metadata: snapshot.metadata
                )
                
                let filteredScreens = viewModel.filteredScreens
                if filteredScreens.isEmpty {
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
    
    private var comparisonOrigin: ComparedInteractionOrigin {
        .history(sessionTitle: file.displayFileName)
    }

    private func interactionRow(for interaction: DiagnosticSessionSnapshot.Interaction) -> some View {
        NavigationLink {
            NetworkInteractionPagedDetailView(
                interactionIDs: { viewModel.filteredScreens.displayedInteractionIDs },
                initialInteractionID: interaction.id,
                detail: archivedDetail(for:)
            )
        } label: {
            TraceNetworkInteractionRow(interaction: interaction)
        }
        .comparableInteraction(ComparableInteractionReference(
            interactionID: interaction.id,
            origin: comparisonOrigin,
            payload: { viewModel.interaction(for: interaction.id) }
        ))
    }

    @ViewBuilder
    private func archivedDetail(for id: String) -> some View {
        if let full = viewModel.interaction(for: id) {
            NetworkInteractionDetailView(archivedInteraction: full, comparisonOrigin: comparisonOrigin)
        } else {
            Text(verbatim: "Missing interaction payload.")
                .foregroundColor(.secondary)
                .navigationBarTitle(verbatim: "Request Detail", displayMode: .inline)
        }
    }
    
}
