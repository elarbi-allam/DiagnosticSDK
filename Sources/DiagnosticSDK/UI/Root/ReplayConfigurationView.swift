import SwiftUI

struct ReplayConfigurationView: View {
    @StateObject private var viewModel = ReplayConfigurationViewModel()
    @ObservedObject private var comparisonSelection = InteractionComparisonSelection.shared
    @Environment(\.interactionComparisonPresenter) private var presentComparison

    var body: some View {
        Group {
            if viewModel.isReplayActive {
                List {
                    ReplaySessionStatusSection(
                        traceTitle: viewModel.traceTitle,
                        servedRecordCount: viewModel.recordCount(for: .served),
                        replayableRecordCount: viewModel.replayableRecordCount,
                        onStop: viewModel.stopReplay
                    )
                    matchingRulesSection
                    servingOrderSection
                    recordsSection
                }
                .listStyle(InsetGroupedListStyle())
            } else if let restorationFailureExplanation = viewModel.restorationFailureExplanation {
                DiagnosticEmptyStateView(
                    title: "Replay paused",
                    systemImage: "pause.circle",
                    message: restorationFailureExplanation
                )
            } else {
                DiagnosticEmptyStateView(
                    title: "Replay inactive",
                    systemImage: "play.slash",
                    message: "Swipe a session in History, then tap Replay."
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
        }
    }

    private func openOrCompare(_ record: ReplayRecordItem, comparableReference: ComparableInteractionReference) {
        guard let presentComparison, let comparison = comparisonSelection.comparison(with: comparableReference) else {
            viewModel.open(record)
            return
        }
        presentComparison(comparison)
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

    private var recordsSection: some View {
        Section {
            if viewModel.visibleRecords.isEmpty {
                Image(systemName: viewModel.recordFilter.symbolName)
                    .font(.title2)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .accessibilityLabel(verbatim: "No recordings in this filter")
            } else {
                ForEach(viewModel.visibleRecords) { record in
                    let comparableReference = viewModel.comparableReference(of: record)
                    ReplayRecordRow(
                        record: record,
                        onOpen: { openOrCompare(record, comparableReference: comparableReference) },
                        onToggle: { isEnabled in
                            viewModel.setInteractionEnabled(record.id, isEnabled: isEnabled)
                        }
                    )
                    .comparableInteraction(comparableReference, opensComparisonOnTap: false)
                }
            }
        } header: {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(ReplayRecordFilter.allCases, id: \.self) { filter in
                        ReplayCounterChip(
                            symbolName: filter.symbolName,
                            count: viewModel.recordCount(for: filter),
                            tint: filter.tint,
                            isSelected: viewModel.recordFilter == filter,
                            action: { viewModel.recordFilter = filter }
                        )
                        .accessibilityLabel(verbatim: "\(filter.accessibilityName), \(viewModel.recordCount(for: filter))")
                    }
                }
                .padding(.vertical, 4)
            }
            .textCase(nil)
        }
    }
}
