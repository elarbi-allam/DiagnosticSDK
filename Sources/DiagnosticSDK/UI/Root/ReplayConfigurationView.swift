import SwiftUI

struct ReplayConfigurationView: View {
    @StateObject private var viewModel = ReplayConfigurationViewModel()
    @ObservedObject private var comparisonSelection = InteractionComparisonSelection.shared
    @Environment(\.interactionComparisonPresenter) private var presentComparison
    @State private var isConfirmingOriginalSessionRestore = false
    @State private var isChoosingSession = false

    var body: some View {
        Group {
            if viewModel.isReplayActive {
                List {
                    ReplaySessionStatusSection(
                        traceTitle: viewModel.traceTitle,
                        servedRecordCount: viewModel.recordCount(for: .served),
                        replayableRecordCount: viewModel.replayableRecordCount,
                        almostReplayedCount: viewModel.almostReplayedLiveInteractionIDs.count,
                        matchingSettingsSummary: viewModel.matchingSettingsSummary,
                        onFixAlmostReplayed: viewModel.fixAlmostReplayedRequests,
                        onStop: viewModel.stopReplay,
                        matchingSettings: { ReplayMatchingSettingsView(viewModel: viewModel) }
                    )
                    if viewModel.modifiedResponseCount > 0 {
                        modifiedResponsesSection
                    }
                    recordsFilterSection
                    recordGroupSections
                }
                .listStyle(InsetGroupedListStyle())
            } else if let restorationFailureExplanation = viewModel.restorationFailureExplanation {
                DiagnosticEmptyStateView(
                    title: "Replay paused",
                    systemImage: "pause.circle",
                    message: restorationFailureExplanation,
                    actionTitle: "Choose a session",
                    action: { isChoosingSession = true }
                )
            } else {
                DiagnosticEmptyStateView(
                    title: "Replay inactive",
                    systemImage: "play.slash",
                    message: "Replay answers the app's calls with the responses of a saved session, without reaching the server.",
                    actionTitle: "Choose a session",
                    action: { isChoosingSession = true }
                )
            }
        }
        .navigationBarTitle(verbatim: "Replay", displayMode: .inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                if viewModel.isReplayActive {
                    ReplayIconLegendButton()
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                if viewModel.isReplayActive {
                    NavigationLink {
                        ReplayMatchingSettingsView(viewModel: viewModel)
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel(verbatim: "Matching settings")
                }
            }
        }
        .replayIconLegendHost()
        .sheet(item: $viewModel.endpointRulesTarget) { target in
            ReplayEndpointRulesView(target: target)
        }
        .sheet(item: $viewModel.mismatchTarget) { target in
            ReplayMismatchView(target: target)
        }
        .sheet(item: $viewModel.fieldPickerSection) { section in
            ReplayFieldPickerView(section: section, viewModel: viewModel)
        }
        .sheet(item: $viewModel.responseEditorTarget) { target in
            ReplayResponseEditorView(target: target)
        }
        .sheet(isPresented: $isChoosingSession) {
            ReplaySessionPickerView()
        }
        .onChange(of: viewModel.isReplayActive) { isReplayActive in
            if isReplayActive {
                isChoosingSession = false
            }
        }
    }

    private var modifiedResponsesSection: some View {
        Section {
            Label {
                Text(verbatim: viewModel.modifiedResponseCount == 1 ? "1 modified response" : "\(viewModel.modifiedResponseCount) modified responses")
            } icon: {
                Image(systemName: "pencil.circle.fill")
                    .foregroundStyle(.orange)
            }
            Button(role: .destructive) {
                isConfirmingOriginalSessionRestore = true
            } label: {
                Label(verbatim: "Restore Original Session", systemImage: "arrow.uturn.backward")
            }
            .confirmationDialog(
                Text(verbatim: "Restore the original session?"),
                isPresented: $isConfirmingOriginalSessionRestore,
                titleVisibility: .visible
            ) {
                Button(role: .destructive, action: viewModel.restoreOriginalSession) {
                    Text(verbatim: "Restore Original Session")
                }
            } message: {
                Text(verbatim: "Every modified response goes back to what was recorded, in this session file too.")
            }
        } footer: {
            Text(verbatim: "Modified responses are saved in the session file, so they travel with it when you share it.")
        }
    }

    private func openOrCompare(_ record: ReplayRecordItem, comparableReference: ComparableInteractionReference) {
        guard let presentComparison, let comparison = comparisonSelection.comparison(with: comparableReference) else {
            viewModel.open(record)
            return
        }
        presentComparison(comparison)
    }

    private var recordsFilterSection: some View {
        Section {
            if viewModel.isLoadingRecords {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .center)
            } else if viewModel.visibleRecordGroups.isEmpty {
                Text(verbatim: "No recordings in this filter")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } header: {
            HStack {
                Text(verbatim: "Recordings")
                Spacer()
                ReplayRecordFilterMenu(
                    selectedFilter: $viewModel.recordFilter,
                    recordCount: viewModel.recordCount(for:)
                )
            }
            .textCase(nil)
        }
    }

    private var recordGroupSections: some View {
        ForEach(viewModel.visibleRecordGroups) { recordGroup in
            Section {
                ForEach(recordGroup.records) { record in
                    let comparableReference = viewModel.comparableReference(of: record)
                    ReplayRecordRow(
                        record: record,
                        onOpen: { openOrCompare(record, comparableReference: comparableReference) },
                        onToggle: { isEnabled in
                            viewModel.setInteractionEnabled(record.id, isEnabled: isEnabled)
                        },
                        onEditResponse: { viewModel.editResponse(of: record) },
                        onRestoreOriginalResponse: { viewModel.restoreOriginalResponse(of: record) }
                    )
                    .comparableInteraction(comparableReference, opensComparisonOnTap: false)
                }
            } header: {
                ReplayRecordGroupHeader(endpoint: recordGroup.endpoint, recordCount: recordGroup.records.count)
            }
        }
    }
}

private struct ReplayMatchingSettingsView: View {
    @ObservedObject var viewModel: ReplayConfigurationViewModel

    var body: some View {
        List {
            matchingRulesSection
            servingOrderSection
        }
        .listStyle(InsetGroupedListStyle())
        .navigationBarTitle(verbatim: "Matching settings", displayMode: .inline)
    }

    private var matchingRulesSection: some View {
        Section {
            ReplayLockedRuleRow()
            ForEach(viewModel.sectionRules) { sectionRule in
                ReplaySectionRuleRow(
                    sectionRule: sectionRule,
                    onToggle: { isCompared in
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            viewModel.setSection(sectionRule.section, isCompared: isCompared)
                        }
                    },
                    onAddIgnoredField: {
                        viewModel.fieldPickerSection = sectionRule.section
                    },
                    onRemoveIgnoredField: { ignoredField in
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            viewModel.stopIgnoring(ignoredField)
                        }
                    }
                )
            }
            if !viewModel.endpointRuleGroups.isEmpty {
                ReplayEndpointRuleGroupsRow(
                    endpointRuleGroups: viewModel.endpointRuleGroups,
                    onOpen: viewModel.openRules(of:)
                )
            }
        } header: {
            Label(verbatim: "Match on", systemImage: "slider.horizontal.3")
                .textCase(nil)
        } footer: {
            Text(verbatim: "Turn a part off to leave it out of matching entirely. Ignored fields apply to every request: tap Ignore a field to add one, or × to compare it again.")
        }
    }

    private var servingOrderSection: some View {
        Section {
            ReplayServingOrderRow(
                servesMatchesInSequence: viewModel.servesMatchesInSequence,
                onToggle: { servesMatchesInSequence in
                    withAnimation(.easeInOut(duration: 0.2)) {
                        viewModel.setServesMatchesInSequence(servesMatchesInSequence)
                    }
                }
            )
        } header: {
            Label(verbatim: "When several recordings match", systemImage: "square.stack.3d.up")
                .textCase(nil)
        } footer: {
            Text(verbatim: viewModel.servesMatchesInSequence
                ? "Each call gets the next matching recording, in recorded order. Once all are used, the last one keeps answering."
                : "Every call gets the first matching recording in the list.")
        }
    }
}
