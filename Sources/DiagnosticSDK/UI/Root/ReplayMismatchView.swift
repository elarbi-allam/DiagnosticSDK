import SwiftUI
import UIKit

struct ReplayMismatchView: View {
    private static let candidateSwipeMinimumDistance: CGFloat = 40

    @StateObject private var viewModel: ReplayMismatchViewModel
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
                } else if !viewModel.pathAlignments.isEmpty {
                    ReplayPathAlignmentList(
                        endpoint: viewModel.liveEndpoint,
                        pathAlignments: viewModel.pathAlignments,
                        onCompareFromSharedPathEnd: { pathAlignment in
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation(.easeInOut(duration: 0.2)) { viewModel.compareFromSharedPathEnd(pathAlignment) }
                        }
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
                        Image(systemName: "doc.text.magnifyingglass")
                    }
                    .accessibilityLabel(verbatim: "Open live request details")
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .replayResizableSheetDetents(opensExpanded: true)
        .onChange(of: viewModel.matchResolutionCount) { _ in
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
    }

    private func comparisonList(_ comparison: ReplayCandidateComparison) -> some View {
        List {
            Section {
                ReplayMismatchSummary(
                    endpoint: viewModel.liveEndpoint,
                    comparison: comparison,
                    recordingServedCount: viewModel.servedCount(of: comparison),
                    position: viewModel.selectedComparisonPosition,
                    totalCount: viewModel.hasSeveralComparisons ? viewModel.comparisons.count : nil,
                    onShowComparison: { offset in
                        withAnimation(.easeInOut(duration: 0.2)) { viewModel.showComparison(offsetBy: offset) }
                    }
                )
            }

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
                        Label(verbatim: "\(sectionComparison.identicalFieldCount)", systemImage: "equal.circle")
                            .accessibilityLabel(verbatim: "\(sectionComparison.identicalFieldCount) identical fields")
                    }
                }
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
            } footer: {
                Text(verbatim: "Record this flow again to replay it.")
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
    let position: Int
    let totalCount: Int?
    let onShowComparison: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let endpoint {
                ReplayEndpointHeader(endpoint: endpoint)
            }

            HStack(spacing: 12) {
                Image(systemName: liveRequestSource.symbolName)
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(liveRequestSource.tint)
                    .transition(.scale.combined(with: .opacity))
                    .id(comparison.isMatching)

                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: comparison.isMatching ? "Replays on next call" : "\(comparison.blockingDifferenceCount) to resolve")
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    ReplayCallJourney(
                        recordedAt: comparison.recordedInteraction.startedAt,
                        recordingServedCount: recordingServedCount
                    )
                }

                Spacer(minLength: 8)

                if let totalCount {
                    ReplayCandidatePager(position: position, totalCount: totalCount, onShowComparison: onShowComparison)
                }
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
        }
        .padding(.vertical, 6)
    }

    private var liveRequestSource: ReplayLiveRequestSource {
        comparison.isMatching ? .resolved : .missed
    }
}

private struct ReplayCallJourney: View {
    let recordedAt: Date
    let recordingServedCount: Int

    var body: some View {
        HStack(spacing: 10) {
            Label(verbatim: "Network", systemImage: ReplayLiveRequestSource.network.symbolName)
                .accessibilityLabel(verbatim: "This call was served by the network")
            Label {
                Text(recordedAt, style: .time)
            } icon: {
                Image(systemName: "archivebox")
            }
            .accessibilityLabel(verbatim: "Closest recording")
            if recordingServedCount > 0 {
                Label(verbatim: "\(recordingServedCount)", systemImage: ReplayLiveRequestSource.replayed.symbolName)
                    .foregroundStyle(ReplayLiveRequestSource.replayed.tint)
                    .accessibilityLabel(verbatim: "This recording was already served \(recordingServedCount) times to other calls")
            }
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.secondary)
        .labelStyle(ReplayCompactLabelStyle())
    }
}

private struct ReplayCompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon
            configuration.title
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
    let position: Int
    let totalCount: Int
    let onShowComparison: (Int) -> Void

    var body: some View {
        HStack(spacing: 2) {
            Button { onShowComparison(-1) } label: {
                Image(systemName: "chevron.left").frame(width: 28, height: 28)
            }
            .accessibilityLabel(verbatim: "Previous recording")
            Text(verbatim: "\(position)/\(totalCount)")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Button { onShowComparison(1) } label: {
                Image(systemName: "chevron.right").frame(width: 28, height: 28)
            }
            .accessibilityLabel(verbatim: "Next recording")
        }
        .buttonStyle(.borderless)
        .font(.subheadline.weight(.semibold))
    }
}

private enum ReplaySectionStatus {
    case matching
    case blocking
    case notCompared
    case notComparable

    init(_ sectionComparison: ReplaySectionComparison) {
        if !sectionComparison.isCompared {
            self = .notCompared
        } else if !sectionComparison.isComparable {
            self = .notComparable
        } else {
            self = sectionComparison.isMatching ? .matching : .blocking
        }
    }

    var symbolName: String {
        switch self {
        case .matching: return "checkmark"
        case .blocking: return "xmark"
        case .notCompared: return "minus"
        case .notComparable: return "questionmark"
        }
    }

    var tint: Color {
        switch self {
        case .matching: return .green
        case .blocking: return .orange
        case .notCompared, .notComparable: return .gray
        }
    }

    var accessibilityDescription: String {
        switch self {
        case .matching: return "matches"
        case .blocking: return "differs"
        case .notCompared: return "not compared"
        case .notComparable: return "cannot be compared"
        }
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
                    ReplayFieldValueLine(symbolName: "iphone", value: difference.liveValue, symbolColor: .orange, valueColor: .primary)
                    ReplayFieldValueLine(symbolName: "archivebox", value: difference.recordedValue, symbolColor: .secondary, valueColor: .secondary)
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

private struct ReplayFieldValueLine: View {
    let symbolName: String
    let value: String?
    let symbolColor: Color
    let valueColor: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: symbolName)
                .font(.caption2)
                .foregroundStyle(symbolColor)
                .frame(width: 14)
            if let value {
                Text(value.isEmpty ? "\"\"" : value)
                    .font(.caption.monospaced())
                    .foregroundStyle(valueColor)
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

private struct ReplayPathAlignmentList: View {
    let endpoint: ReplayEndpoint?
    let pathAlignments: [ReplayPathAlignment]
    let onCompareFromSharedPathEnd: (ReplayPathAlignment) -> Void

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    if let endpoint {
                        ReplayEndpointHeader(endpoint: endpoint)
                    }
                    Text(verbatim: "No recording has this exact path.")
                        .font(.headline)
                }
                .padding(.vertical, 6)
            } footer: {
                Text(verbatim: "These recordings end the same way. Compare only that end, and they answer this call next time.")
            }

            Section {
                ForEach(pathAlignments) { pathAlignment in
                    VStack(alignment: .leading, spacing: 8) {
                        ReplayEndpointHeader(endpoint: pathAlignment.recordedEndpoint)
                        Button {
                            onCompareFromSharedPathEnd(pathAlignment)
                        } label: {
                            Label(verbatim: "Compare from \(pathAlignment.route)", systemImage: "signpost.right")
                                .font(.footnote.weight(.semibold))
                        }
                        .buttonStyle(.borderless)
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Label(verbatim: "Recorded", systemImage: "archivebox")
                    .textCase(nil)
            }
        }
        .listStyle(InsetGroupedListStyle())
    }
}
