import SwiftUI
import UIKit

struct ReplayMismatchView: View {
    private static let candidateSwipeMinimumDistance: CGFloat = 40

    @StateObject private var viewModel: ReplayMismatchViewModel
    @State private var exclusiveServingCandidate: ReplayCandidateComparison?
    @Environment(\.dismiss) private var dismiss

    init(target: ReplayMismatchTarget) {
        _viewModel = StateObject(wrappedValue: ReplayMismatchViewModel(target: target))
    }

    var body: some View {
        NavigationView {
            Group {
                if let comparison = viewModel.selectedComparison {
                    comparisonList(comparison)
                } else if !viewModel.unavailableRecordings.isEmpty {
                    ReplayUnavailableRecordingsList(
                        endpoint: viewModel.liveEndpoint,
                        unavailableRecordings: viewModel.unavailableRecordings
                    )
                } else {
                    DiagnosticEmptyStateView(
                        title: "Nothing to compare",
                        systemImage: "tray",
                        message: "No active recording shares this method and path."
                    )
                }
            }
            .navigationBarTitle(verbatim: "Match check", displayMode: .inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(verbatim: "Done") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarLeading) {
                    NavigationLink {
                        NetworkInteractionDetailView(interactionId: viewModel.liveInteractionID)
                    } label: {
                        Text(verbatim: "Live request")
                    }
                    .accessibilityHint(verbatim: "Shows the request the app just sent")
                }
            }
            .overlay(alignment: .bottom) {
                if viewModel.exclusivelyServedRecordingUndo != nil {
                    DiagnosticUndoToast(
                        message: "Other recordings turned off",
                        systemImage: "checkmark.circle",
                        onUndo: { withAnimation(.easeInOut(duration: 0.2)) { viewModel.undoExclusiveServing() } },
                        onCommit: viewModel.commitExclusiveServing
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: viewModel.exclusivelyServedRecordingUndo)
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .replayIconLegendHost()
        .interactionComparisonHost()
        .replayResizableSheetDetents(opensExpanded: true)
        .onChange(of: viewModel.matchResolutionCount) { _ in
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        .onDisappear(perform: viewModel.commitExclusiveServing)
        .confirmationDialog(
            Text(verbatim: "Serve only this recording?"),
            isPresented: Binding(
                get: { exclusiveServingCandidate != nil },
                set: { if !$0 { exclusiveServingCandidate = nil } }
            ),
            titleVisibility: .visible,
            presenting: exclusiveServingCandidate
        ) { candidate in
            Button(verbatim: "Serve Only This Recording") {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                withAnimation(.easeInOut(duration: 0.2)) { viewModel.serveExclusively(candidate) }
            }
            Button(verbatim: "Cancel", role: .cancel) {}
        } message: { candidate in
            Text(verbatim: exclusiveServingMessage(for: candidate))
        }
    }

    private func exclusiveServingMessage(for candidate: ReplayCandidateComparison) -> String {
        let otherRecordingCount = viewModel.otherRecordingCount
        let turnedOffDescription = otherRecordingCount == 1
            ? "The other recording of this endpoint is turned off"
            : "The \(otherRecordingCount) other recordings of this endpoint are turned off"
        guard !candidate.isMatching else { return turnedOffDescription + ", so matching calls always get this one." }
        return turnedOffDescription + ". This one answers once its \(candidate.blockingDifferenceCount) remaining differences are ignored."
    }

    private func candidateActionsSection(_ comparison: ReplayCandidateComparison) -> some View {
        Section {
            NavigationLink {
                NetworkInteractionDetailView(archivedInteraction: comparison.recordedInteraction, comparisonOrigin: viewModel.recordingOrigin)
            } label: {
                Label(verbatim: "View recording", systemImage: "archivebox")
            }
            if let liveInteraction = viewModel.liveInteraction {
                NavigationLink {
                    InteractionDiffView(comparison: InteractionComparison(
                        top: ComparedInteraction(interaction: liveInteraction, origin: .live),
                        bottom: ComparedInteraction(interaction: comparison.recordedInteraction, origin: viewModel.recordingOrigin)
                    ))
                } label: {
                    Label(verbatim: "Compare with live request", systemImage: "rectangle.split.1x2")
                }
            }
            if viewModel.hasSeveralComparisons {
                Button {
                    exclusiveServingCandidate = comparison
                } label: {
                    Label(verbatim: "Serve only this recording", systemImage: "checkmark.circle")
                }
            }
        } header: {
            HStack {
                Text(verbatim: viewModel.hasSeveralComparisons ? "Recording \(viewModel.selectedComparisonPosition) of \(viewModel.comparisons.count)" : "Recording")
                Spacer(minLength: 8)
                if viewModel.hasSeveralComparisons {
                    ReplayCandidatePager(onShowComparison: { offset in
                        withAnimation(.easeInOut(duration: 0.2)) { viewModel.showComparison(offsetBy: offset) }
                    })
                }
            }
            .textCase(nil)
        }
    }

    private func comparisonList(_ comparison: ReplayCandidateComparison) -> some View {
        List {
            Section {
                ReplayMismatchSummary(
                    endpoint: viewModel.liveEndpoint,
                    comparison: comparison,
                    recordingServedCount: viewModel.servedCount(of: comparison)
                )
            }

            candidateActionsSection(comparison)

            ForEach(comparison.sections.filter(\.hasInspectableDifferences)) { sectionComparison in
                Section {
                    ForEach(sectionComparison.differences) { difference in
                        ReplayFieldDifferenceRow(
                            difference: difference,
                            onIgnore: { scopeChoice in
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { viewModel.ignore(difference, scopeChoice: scopeChoice) }
                            },
                            onRestore: {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { viewModel.stopIgnoring(difference) }
                            }
                        )
                    }
                } header: {
                    Label(sectionComparison.section.title, systemImage: sectionComparison.section.symbolName)
                        .foregroundStyle(sectionComparison.section.tint)
                        .textCase(nil)
                } footer: {
                    if sectionComparison.identicalFieldCount > 0 {
                        Label(verbatim: "\(sectionComparison.identicalFieldCount) identical", systemImage: "equal.circle")
                            .accessibilityLabel(verbatim: "\(sectionComparison.identicalFieldCount) identical fields")
                    }
                }
            }

            Section {
                ReplayIconLegendLink()
            }
        }
        .listStyle(InsetGroupedListStyle())
        .simultaneousGesture(candidateSwipeGesture)
    }

    private var candidateSwipeGesture: some Gesture {
        DragGesture(minimumDistance: Self.candidateSwipeMinimumDistance)
            .onEnded { value in
                guard
                    viewModel.hasSeveralComparisons,
                    abs(value.translation.width) > abs(value.translation.height) * 2
                else { return }
                withAnimation(.easeInOut(duration: 0.2)) {
                    viewModel.showComparison(offsetBy: value.translation.width < 0 ? 1 : -1)
                }
            }
    }
}

private struct ReplayUnavailableRecordingsList: View {
    let endpoint: ReplayEndpoint?
    let unavailableRecordings: [ReplayUnavailableRecording]

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 14) {
                    if let endpoint {
                        ReplayEndpointHeader(endpoint: endpoint)
                    }
                    HStack(spacing: 12) {
                        Image(systemName: ReplayLiveRequestSource.unavailableRecording.symbolName)
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(verbatim: "Recording can't be replayed")
                            .font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ReplayEndpointStatusPills()
                }
                .padding(.vertical, 6)
            }

            Section {
                ForEach(unavailableRecordings, id: \.interaction.id) { unavailableRecording in
                    HStack(spacing: 12) {
                        Image(systemName: unavailableRecording.availability.symbolName)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 28)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(unavailableRecording.availability.title)
                                .font(.subheadline.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                            Text(unavailableRecording.availability.guidance)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            (Text(Image(systemName: "archivebox")) + Text(verbatim: " ") + Text(unavailableRecording.interaction.startedAt, style: .time))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Label(verbatim: "Recorded", systemImage: "archivebox")
                    .textCase(nil)
            }
        }
        .listStyle(InsetGroupedListStyle())
    }
}

private extension ReplaySectionComparison {
    var hasInspectableDifferences: Bool {
        isCompared && isComparable && !differences.isEmpty
    }
}

private struct ReplayMismatchSummary: View {
    let endpoint: ReplayEndpoint?
    let comparison: ReplayCandidateComparison
    let recordingServedCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let endpoint {
                ReplayEndpointHeader(endpoint: endpoint)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: statusTitle)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(liveRequestSource.tint)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: statusExplanation)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: recordingDetails)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .animation(.easeInOut(duration: 0.2), value: comparison.isMatching)

            VStack(alignment: .leading, spacing: 6) {
                ReplayEndpointStatusPills()
                HStack(spacing: 6) {
                    ForEach(comparison.sections) { sectionComparison in
                        ReplaySectionStatusPill(
                            title: sectionComparison.section.title,
                            symbolName: sectionComparison.section.symbolName,
                            status: ReplaySectionStatus(sectionComparison)
                        )
                    }
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private var liveRequestSource: ReplayLiveRequestSource {
        comparison.isMatching ? .resolved : .missed
    }

    private var statusTitle: String {
        guard !comparison.isMatching else { return "Replays on next call" }
        return comparison.blockingDifferenceCount == 1 ? "1 difference to resolve" : "\(comparison.blockingDifferenceCount) differences to resolve"
    }

    private var statusExplanation: String {
        comparison.isMatching
            ? "This call went to the network. The next identical call gets this recording."
            : "This call went to the network. Ignore the fields below to replay it."
    }

    private var recordingDetails: String {
        let recordedAt = "Recorded at \(comparison.recordedInteraction.startedAt.formatted(date: .omitted, time: .standard))"
        switch recordingServedCount {
        case 0: return recordedAt + " · Not served yet"
        case 1: return recordedAt + " · Served once"
        default: return recordedAt + " · Served \(recordingServedCount) times"
        }
    }
}

private struct ReplayEndpointStatusPills: View {
    var body: some View {
        HStack(spacing: 6) {
            ReplaySectionStatusPill(title: "Method", symbolName: "arrow.up.arrow.down.circle", status: .matching)
            ReplaySectionStatusPill(title: "Path", symbolName: "signpost.right", status: .matching)
        }
    }
}

private struct ReplayCandidatePager: View {
    let onShowComparison: (Int) -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button { onShowComparison(-1) } label: {
                Image(systemName: "chevron.left").frame(width: 32, height: 28)
            }
            .accessibilityLabel(verbatim: "Previous recording")
            Button { onShowComparison(1) } label: {
                Image(systemName: "chevron.right").frame(width: 32, height: 28)
            }
            .accessibilityLabel(verbatim: "Next recording")
        }
        .buttonStyle(.borderless)
        .font(.subheadline.weight(.semibold))
    }
}

private struct ReplaySectionStatusPill: View {
    let title: String
    let symbolName: String
    let status: ReplaySectionStatus

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: status.symbolName)
                .font(.caption2.weight(.heavy))
            Text(title)
                .font(.caption.weight(.semibold))
        }
        .foregroundStyle(status.tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(status.tint.opacity(0.14), in: Capsule())
        .opacity(status == .notCompared ? 0.6 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(verbatim: "\(title) \(status.accessibilityDescription)")
    }
}

private struct ReplayFieldDifferenceRow: View {
    let difference: ReplayFieldDifference
    let onIgnore: (ReplayRuleScopeChoice) -> Void
    let onRestore: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(fieldTitle)
                    .font(.footnote.monospaced().weight(.semibold))
                    .strikethrough(difference.isIgnored)
                    .foregroundStyle(difference.isIgnored ? .secondary : .primary)

                if let ignoringRule = difference.ignoringRule {
                    Label(verbatim: "Ignored", systemImage: ignoringRule.scope.symbolName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                } else {
                    ReplayFieldValueLine(side: .live, value: difference.liveValue)
                    ReplayFieldValueLine(side: .recorded, value: difference.recordedValue)
                }
            }

            Spacer(minLength: 8)

            if difference.isIgnored {
                Button(action: onRestore) {
                    Image(systemName: "arrow.uturn.backward.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(verbatim: "Compare \(fieldTitle) again")
            } else {
                Menu {
                    ForEach(ReplayRuleScopeChoice.allCases, id: \.self) { scopeChoice in
                        Button { onIgnore(scopeChoice) } label: {
                            Label(verbatim: scopeChoice.title, systemImage: scopeChoice.symbolName)
                        }
                    }
                } label: {
                    ReplayIgnoreCapsule(symbolName: "eye.slash")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .accessibilityLabel(verbatim: "Ignore \(fieldTitle)")
            }
        }
        .padding(.vertical, 4)
        .listRowBackground(difference.isIgnored ? Color.green.opacity(0.08) : nil)
    }

    private var fieldTitle: String {
        difference.fieldKey == ReplayRequestDescription.wholeBodyFieldKey ? "Whole body" : difference.fieldKey
    }
}

private enum ReplayFieldValueSide {
    case live
    case recorded

    var symbolName: String {
        switch self {
        case .live: return "iphone"
        case .recorded: return "archivebox"
        }
    }
}

private struct ReplayFieldValueLine: View {
    let side: ReplayFieldValueSide
    let value: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: side.symbolName)
                .font(.caption2)
                .foregroundStyle(side == .live ? Color.orange : .secondary)
                .frame(width: 14)
            if let value {
                Text(value.isEmpty ? "\"\"" : value)
                    .font(.caption.monospaced())
                    .foregroundStyle(side == .live ? Color.primary : .secondary)
                    .lineLimit(3)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            } else {
                Image(systemName: "circle.slash")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel(verbatim: "Missing")
            }
        }
    }
}
