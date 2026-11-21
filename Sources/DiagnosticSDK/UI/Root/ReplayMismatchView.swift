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
                        .safeAreaInset(edge: .bottom) {
                            ReplayRuleScopeSelector(selection: $viewModel.ruleScopeChoice)
                        }
                } else {
                    DiagnosticEmptyStateView(
                        title: "Nothing to compare",
                        systemImage: "tray",
                        message: "No active recording shares this method and path."
                    )
                }
            }
            .navigationBarTitle("Match check", displayMode: .inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink {
                        NetworkInteractionDetailView(interactionId: viewModel.liveInteractionID)
                    } label: {
                        Image(systemName: "doc.text.magnifyingglass")
                    }
                    .accessibilityLabel("Open live request details")
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .replayResizableSheetDetents()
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
                            onIgnore: {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { viewModel.ignore(difference) }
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
                        Label("\(sectionComparison.identicalFieldCount)", systemImage: "equal.circle")
                            .accessibilityLabel("\(sectionComparison.identicalFieldCount) identical fields")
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

private extension ReplaySectionComparison {
    var hasInspectableDifferences: Bool {
        isCompared && isComparable && !differences.isEmpty
    }
}

private struct ReplayMismatchSummary: View {
    let endpoint: ReplayEndpoint?
    let comparison: ReplayCandidateComparison
    let position: Int
    let totalCount: Int?
    let onShowComparison: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let endpoint {
                HStack(spacing: 8) {
                    ReplayMethodBadge(method: endpoint.method)
                    Text(endpoint.path)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
            }

            HStack(spacing: 12) {
                Image(systemName: comparison.isMatching ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(comparison.isMatching ? Color.green : Color.orange)
                    .transition(.scale.combined(with: .opacity))
                    .id(comparison.isMatching)

                VStack(alignment: .leading, spacing: 2) {
                    Text(comparison.isMatching ? "Replays next time" : "\(comparison.blockingDifferenceCount) to resolve")
                        .font(.headline)
                    (Text(Image(systemName: "archivebox")) + Text(" ") + Text(comparison.recordedInteraction.startedAt, style: .time))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 8)

                if let totalCount {
                    ReplayCandidatePager(position: position, totalCount: totalCount, onShowComparison: onShowComparison)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ReplaySectionStatusPill(title: "Path", symbolName: "lock.fill", status: .matching)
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
            .accessibilityLabel("Previous recording")
            Text("\(position)/\(totalCount)")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Button { onShowComparison(1) } label: {
                Image(systemName: "chevron.right").frame(width: 28, height: 28)
            }
            .accessibilityLabel("Next recording")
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
        .accessibilityLabel("\(title) \(status.accessibilityDescription)")
    }
}

private struct ReplayFieldDifferenceRow: View {
    let difference: ReplayFieldDifference
    let onIgnore: () -> Void
    let onRestore: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(fieldTitle)
                    .font(.footnote.monospaced().weight(.semibold))
                    .strikethrough(difference.isIgnored)
                    .foregroundStyle(difference.isIgnored ? .secondary : .primary)

                if let ignoringRule = difference.ignoringRule {
                    Label("Ignored", systemImage: ignoringRule.scope.symbolName)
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
                .accessibilityLabel("Compare \(fieldTitle) again")
            } else {
                Button(action: onIgnore) {
                    Label("Ignore", systemImage: "eye.slash")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color.orange, in: Capsule())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Ignore \(fieldTitle)")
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
                    .accessibilityLabel("Missing")
            }
        }
    }
}

private struct ReplayRuleScopeSelector: View {
    @Binding var selection: ReplayRuleScopeChoice

    var body: some View {
        HStack(spacing: 4) {
            ForEach(ReplayRuleScopeChoice.allCases, id: \.self) { choice in
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { selection = choice }
                } label: {
                    Label(choice.title, systemImage: choice.symbolName)
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .foregroundStyle(selection == choice ? Color.white : Color.primary)
                        .background(selection == choice ? Color.accentColor : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == choice ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Color(.secondarySystemBackground), in: Capsule())
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
    }
}
