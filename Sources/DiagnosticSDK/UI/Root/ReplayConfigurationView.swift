import SwiftUI

struct ReplayConfigurationView: View {
    @StateObject private var viewModel = ReplayConfigurationViewModel()
    @ObservedObject private var replayManager = ReplayManager.shared
    @State private var displayMode: ReplayDisplayMode = .timeline

    var body: some View {
        Group {
            if !viewModel.isReplayActive {
                DiagnosticEmptyStateView(
                    title: "Replay inactive",
                    systemImage: "play.slash",
                    message: "Choose a session in History → Replay."
                )
            } else if viewModel.groups.isEmpty {
                DiagnosticEmptyStateView(
                    title: "No requests",
                    systemImage: "tray",
                    message: "This trace has no network requests."
                )
            } else {
                List {
                    matchingSection
                    activitySection
                    unmatchedRequestsSection
                    recordedRequestsSections
                }
                .listStyle(InsetGroupedListStyle())
                .animation(.default, value: viewModel.unmatchedRequests)
            }
        }
        .navigationBarTitle("Replay", displayMode: .inline)
        .sheet(item: $viewModel.selectedInteractionDetails) { interaction in
            NavigationView {
                NetworkInteractionDetailView(archivedInteraction: interaction)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("Done") {
                                viewModel.selectedInteractionDetails = nil
                            }
                        }
                    }
            }
            .navigationViewStyle(StackNavigationViewStyle())
        }
    }

    private var matchingSection: some View {
        Section {
            Toggle(
                "Replay on",
                isOn: Binding(
                    get: { viewModel.isReplayActive },
                    set: { viewModel.toggleReplayState(isOn: $0) }
                )
            )

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Matching")
                    Spacer()
                    Text(viewModel.matchingModeTitle)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }

                Text("Compares: \(viewModel.matchingModeDetail)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)

            ForEach(viewModel.matchingRuleSummaries) { ruleSummary in
                VStack(alignment: .leading, spacing: 4) {
                    Text(ruleSummary.title)
                        .font(.subheadline)

                    Text(ruleSummary.fieldNames.joined(separator: ", "))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        } footer: {
            Text("The matching mode is chosen in History when you activate replay.")
        }
    }

    private var activitySection: some View {
        Section {
            HStack(spacing: 10) {
                ReplayActivityCounter(
                    title: "Replayed",
                    count: viewModel.servedResponseCount,
                    systemImage: "checkmark.circle.fill",
                    tint: .green
                )
                ReplayActivityCounter(
                    title: "Not matched",
                    count: viewModel.unmatchedRequestCount,
                    systemImage: "exclamationmark.triangle.fill",
                    tint: .orange
                )
            }
            .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))
            .listRowSeparator(.hidden)

            Button {
                viewModel.restartFromFirstRecordedResponses()
            } label: {
                Label("Restart from first responses", systemImage: "arrow.counterclockwise")
            }
        } header: {
            Text("Activity")
        } footer: {
            Text("Identical requests receive their recorded responses in order. Restart to serve the first ones again.")
        }
    }

    @ViewBuilder
    private var unmatchedRequestsSection: some View {
        if !viewModel.unmatchedRequests.isEmpty {
            Section {
                ForEach(viewModel.unmatchedRequests) { request in
                    ReplayUnmatchedRequestRow(request: request) {
                        if let closestRecordedInteraction = request.closestRecordedInteraction {
                            viewModel.selectInteractionForDetails(closestRecordedInteraction)
                        }
                    }
                }
            } header: {
                Text("Not matched")
            } footer: {
                Text("These requests reached the network. Declare volatile fields in DiagnosticConfiguration.replayMatching to stop comparing them.")
            }
        }
    }

    @ViewBuilder
    private var recordedRequestsSections: some View {
        Section {
            Picker("Sorting", selection: $displayMode) {
                Text("Timeline").tag(ReplayDisplayMode.timeline)
                Text("Grouped").tag(ReplayDisplayMode.grouped)
            }
            .pickerStyle(SegmentedPickerStyle())

            if displayMode == .timeline {
                ForEach(viewModel.timelineInteractions, content: interactionRow)
            }
        } header: {
            Text("Recorded requests")
        }

        if displayMode == .grouped {
            ForEach(viewModel.groups) { group in
                Section {
                    ForEach(group.interactions, content: interactionRow)
                } header: {
                    ReplayGroupHeaderView(group: group)
                }
            }
        }
    }

    private func interactionRow(_ interaction: ReplayInteractionItem) -> some View {
        ReplayInteractionToggleRow(
            interaction: interaction,
            servedCount: viewModel.servedCount(of: interaction),
            isEnabled: !replayManager.disabledInteractionIDs.contains(interaction.id),
            onToggle: { isEnabled in
                viewModel.setInteractionEnabled(interaction.id, isEnabled: isEnabled)
            },
            onSelectDetails: {
                viewModel.selectInteractionForDetails(interaction.originalInteraction)
            }
        )
    }
}
