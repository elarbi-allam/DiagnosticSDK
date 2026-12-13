import SwiftUI
import UIKit

struct ReplayMismatchView: View {
    private static let candidateSwipeMinimumDistance: CGFloat = 40

    @StateObject private var viewModel: ReplayMismatchViewModel
    @State private var exclusiveServingCandidate: ReplayCandidateComparison?
    @State private var collapsedSections: Set<ReplayMatchingSection> = []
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
            .navigationBarTitle(verbatim: "Why not replayed?", displayMode: .inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(verbatim: "Done") { dismiss() }
                }
            }
            .overlay(alignment: .bottom) {
                if let pendingUndo = viewModel.pendingUndo {
                    DiagnosticUndoToast(
                        message: pendingUndo.message,
                        systemImage: pendingUndo.systemImage,
                        onUndo: { withAnimation(.easeInOut(duration: 0.2)) { viewModel.undo() } },
                        onCommit: viewModel.commitUndo
                    )
                    .id(viewModel.undoOfferCount)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: viewModel.pendingUndo)
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .replayIconLegendHost()
        .interactionComparisonHost()
        .replayResizableSheetDetents(opensExpanded: true)
        .onChange(of: viewModel.matchResolutionCount) { _ in
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        .onChange(of: viewModel.liveInteractionID) { _ in
            collapsedSections = []
        }
        .onDisappear(perform: viewModel.commitUndo)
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

    private func comparisonList(_ comparison: ReplayCandidateComparison) -> some View {
        List {
            Section {
                ReplayMismatchSummary(
                    endpoint: viewModel.liveEndpoint,
                    comparison: comparison,
                    recordingServedCount: viewModel.servedCount(of: comparison)
                )
                if comparison.blockingDifferenceCount > 1 {
                    ReplayIgnoreAllDifferencesMenu(differenceCount: comparison.blockingDifferenceCount) { scopeChoice in
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { viewModel.ignoreAllBlockingDifferences(scopeChoice: scopeChoice) }
                    }
                }
                if !viewModel.remainingQueuedLiveInteractionIDs.isEmpty {
                    ReplayNextRequestButton(
                        remainingCount: viewModel.remainingQueuedLiveInteractionIDs.count,
                        isProminent: comparison.isMatching
                    ) {
                        withAnimation(.easeInOut(duration: 0.2)) { viewModel.showNextQueuedLiveInteraction() }
                    }
                }
            }

            candidateActionsSection(comparison)

            ForEach(comparison.sections.filter(\.hasInspectableDifferences)) { sectionComparison in
                differencesSection(sectionComparison)
            }

            Section {
                ReplayIconLegendLink()
            }
        }
        .listStyle(InsetGroupedListStyle())
        .simultaneousGesture(candidateSwipeGesture)
    }

    private func candidateActionsSection(_ comparison: ReplayCandidateComparison) -> some View {
        Section {
            NavigationLink {
                NetworkInteractionDetailView(archivedInteraction: comparison.recordedInteraction, comparisonOrigin: viewModel.recordingOrigin)
            } label: {
                ReplayMismatchActionLabel(title: "View recording", explanation: "The response this call gets once replayed", systemImage: "archivebox")
            }
            if let liveInteraction = viewModel.liveInteraction {
                NavigationLink {
                    InteractionDiffView(comparison: InteractionComparison(
                        top: ComparedInteraction(interaction: liveInteraction, origin: .live),
                        bottom: ComparedInteraction(interaction: comparison.recordedInteraction, origin: viewModel.recordingOrigin)
                    ))
                } label: {
                    ReplayMismatchActionLabel(title: "Compare with live request", explanation: "Both requests side by side", systemImage: "rectangle.split.1x2")
                }
            }
            NavigationLink {
                NetworkInteractionDetailView(interactionId: viewModel.liveInteractionID)
            } label: {
                ReplayMismatchActionLabel(title: "Live request", explanation: "What the app just sent", systemImage: "iphone")
            }
            if viewModel.hasSeveralComparisons {
                Button {
                    exclusiveServingCandidate = comparison
                } label: {
                    ReplayMismatchActionLabel(
                        title: "Serve only this recording",
                        explanation: viewModel.otherRecordingCount == 1 ? "Turns off the other recording" : "Turns off the \(viewModel.otherRecordingCount) other recordings",
                        systemImage: "checkmark.circle"
                    )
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

    private func differencesSection(_ sectionComparison: ReplaySectionComparison) -> some View {
        let isCollapsed = collapsedSections.contains(sectionComparison.section)
        return Section {
            if !isCollapsed {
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
            }
        } header: {
            ReplayDifferenceSectionHeader(sectionComparison: sectionComparison, isCollapsed: isCollapsed) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    if isCollapsed {
                        collapsedSections.remove(sectionComparison.section)
                    } else {
                        collapsedSections.insert(sectionComparison.section)
                    }
                }
            }
        } footer: {
            if !isCollapsed, sectionComparison.identicalFieldCount > 0 {
                Label(verbatim: "\(sectionComparison.identicalFieldCount) identical", systemImage: "equal.circle")
                    .accessibilityLabel(verbatim: "\(sectionComparison.identicalFieldCount) identical fields")
            }
        }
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
        VStack(alignment: .leading, spacing: 12) {
            if let endpoint {
                ReplayEndpointHeader(endpoint: endpoint)
            }

            VStack(alignment: .leading, spacing: 4) {
                Label {
                    Text(verbatim: statusTitle)
                } icon: {
                    Image(systemName: comparison.isMatching ? "checkmark.circle.fill" : ReplayLiveRequestSource.missed.symbolName)
                        .foregroundStyle(comparison.isMatching ? Color.green : ReplayLiveRequestSource.missed.tint)
                }
                .font(.headline)
                .foregroundStyle(comparison.isMatching ? Color.green : Color.diagnosticWarningText)
                .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: statusExplanation)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .animation(.easeInOut(duration: 0.2), value: comparison.isMatching)

            if !comparison.isMatching, comparison.comparedDifferenceCount > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: Double(comparison.resolvedDifferenceCount), total: Double(comparison.comparedDifferenceCount))
                        .tint(.green)
                    Text(verbatim: "\(comparison.resolvedDifferenceCount) of \(comparison.comparedDifferenceCount) resolved")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }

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

            if recordingServedCount > 0 {
                Text(verbatim: recordingServedCount == 1 ? "This recording was served once" : "This recording was served \(recordingServedCount) times")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private var recordedTime: String {
        comparison.recordedInteraction.startedAt.formatted(date: .omitted, time: .standard)
    }

    private var statusTitle: String {
        guard !comparison.isMatching else { return "Will replay next time" }
        return comparison.blockingDifferenceCount == 1 ? "1 difference blocks the replay" : "\(comparison.blockingDifferenceCount) differences block the replay"
    }

    private var statusExplanation: String {
        comparison.isMatching
            ? "Repeat the action in the app: this call now gets the recording of \(recordedTime)."
            : "Values changed since the recording of \(recordedTime). Ignore them to replay this call."
    }
}

private struct ReplayIgnoreAllDifferencesMenu: View {
    let differenceCount: Int
    let onIgnore: (ReplayRuleScopeChoice) -> Void

    var body: some View {
        Menu {
            Text(verbatim: "Stop comparing these \(differenceCount) fields")
            ForEach(ReplayRuleScopeChoice.allCases, id: \.self) { scopeChoice in
                Button { onIgnore(scopeChoice) } label: {
                    Label(verbatim: scopeChoice.title, systemImage: scopeChoice.symbolName)
                }
            }
        } label: {
            Label(verbatim: "Ignore all \(differenceCount) differences", systemImage: "eye.slash")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Color.accentColor, in: Capsule())
        }
        .menuStyle(.borderlessButton)
        .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
        .accessibilityHint(verbatim: "Choose whether to ignore them on this endpoint or everywhere")
    }
}

private struct ReplayNextRequestButton: View {
    let remainingCount: Int
    let isProminent: Bool
    let onShowNext: () -> Void

    var body: some View {
        Button(action: onShowNext) {
            HStack(spacing: 8) {
                Text(verbatim: isProminent ? "Next request" : "Skip to next request")
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Text(verbatim: "\(remainingCount) left")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(isProminent ? Color.white.opacity(0.85) : .secondary)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
            }
            .foregroundStyle(isProminent ? Color.white : Color.accentColor)
            .padding(.horizontal, isProminent ? 16 : 0)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(isProminent ? Color.accentColor : Color.clear, in: Capsule())
        }
        .buttonStyle(.borderless)
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        .accessibilityLabel(verbatim: "Next almost replayed request, \(remainingCount) left")
    }
}

private struct ReplayMismatchActionLabel: View {
    let title: String
    let explanation: String
    let systemImage: String

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                Text(verbatim: explanation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
        } icon: {
            Image(systemName: systemImage)
                .foregroundStyle(Color.accentColor)
        }
    }
}

private struct ReplayDifferenceSectionHeader: View {
    let sectionComparison: ReplaySectionComparison
    let isCollapsed: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 8) {
                Label(sectionComparison.section.title, systemImage: sectionComparison.section.symbolName)
                    .foregroundStyle(sectionComparison.section.tint)
                Spacer(minLength: 8)
                Text(verbatim: progressTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(sectionComparison.isMatching ? Color.green : Color.diagnosticWarningText)
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isCollapsed ? -90 : 0))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .textCase(nil)
        .accessibilityLabel(verbatim: "\(sectionComparison.section.title), \(progressTitle)")
        .accessibilityHint(verbatim: isCollapsed ? "Shows the fields" : "Hides the fields")
    }

    private var progressTitle: String {
        let blockingCount = sectionComparison.blockingDifferences.count
        guard blockingCount > 0 else { return "Resolved" }
        return blockingCount == 1 ? "1 to ignore" : "\(blockingCount) to ignore"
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
        .foregroundStyle(status.textTint)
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
                    Label(verbatim: ignoringRule.scope.ignoredTitle, systemImage: ignoringRule.scope.symbolName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                } else {
                    ReplayFieldValueLine(side: .live, value: difference.liveValue, changedRange: changedRanges?.live)
                    ReplayFieldValueLine(side: .recorded, value: difference.recordedValue, changedRange: changedRanges?.recorded)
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

    private var changedRanges: (live: NSRange, recorded: NSRange)? {
        guard let liveValue = difference.liveValue, let recordedValue = difference.recordedValue else { return nil }
        let ranges = TextLineDiff.changedCharacterRanges(old: recordedValue, new: liveValue)
        return (ranges.new, ranges.old)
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

    var highlightColor: Color {
        switch self {
        case .live: return Color.orange.opacity(0.28)
        case .recorded: return Color.secondary.opacity(0.22)
        }
    }
}

private struct ReplayFieldValueLine: View {
    let side: ReplayFieldValueSide
    let value: String?
    let changedRange: NSRange?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: side.symbolName)
                .font(.caption2)
                .foregroundStyle(side == .live ? Color.orange : .secondary)
                .frame(width: 14)
            if let value {
                Text(highlightedValue(value))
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

    private func highlightedValue(_ value: String) -> AttributedString {
        guard !value.isEmpty else { return AttributedString("\"\"") }
        var highlightedValue = AttributedString(value)
        guard
            let changedRange,
            let changedStringRange = Range(changedRange, in: value),
            let changedAttributedRange = Range(changedStringRange, in: highlightedValue)
        else { return highlightedValue }
        highlightedValue[changedAttributedRange].backgroundColor = side.highlightColor
        return highlightedValue
    }
}
