import SwiftUI
import UIKit

struct ReplayRequestDiffView: View {
    @StateObject private var viewModel: ReplayRequestDiffViewModel

    init(liveRequest: RequestDetails, recordedRequest: RequestDetails) {
        _viewModel = StateObject(wrappedValue: ReplayRequestDiffViewModel(liveRequest: liveRequest, recordedRequest: recordedRequest))
    }

    var body: some View {
        VStack(spacing: 0) {
            if viewModel.isComputingDiff {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ReplayDiffSectionPicker(
                    sectionDiffs: viewModel.sectionDiffs,
                    selectedSection: $viewModel.selectedSection
                )
                Divider()
                if let selectedSectionDiff = viewModel.selectedSectionDiff {
                    ReplayDiffNavigator(
                        differenceCount: selectedSectionDiff.differenceCount,
                        focusedDifferenceIndex: viewModel.focusedDifferenceIndex,
                        onFocusDifference: viewModel.focusDifference(offsetBy:)
                    )
                    Divider()
                    if selectedSectionDiff.rows.isEmpty {
                        DiagnosticEmptyStateView(
                            title: selectedSectionDiff.section.emptyTitle,
                            systemImage: selectedSectionDiff.section.symbolName,
                            message: "Neither the live request nor the recording has any."
                        )
                    } else {
                        ReplayDiffPanes(sectionDiff: selectedSectionDiff, focus: viewModel.focus)
                            .ignoresSafeArea(edges: .bottom)
                    }
                }
            }
        }
        .navigationBarTitle(verbatim: "Compare", displayMode: .inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                ReplayIconLegendButton()
            }
        }
    }
}

private struct ReplayDiffSectionPicker: View {
    let sectionDiffs: [ReplaySectionDiff]
    @Binding var selectedSection: ReplayDiffSection

    var body: some View {
        HStack(spacing: 6) {
            ForEach(sectionDiffs) { sectionDiff in
                sectionTab(for: sectionDiff)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func sectionTab(for sectionDiff: ReplaySectionDiff) -> some View {
        let isSelected = sectionDiff.section == selectedSection
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) { selectedSection = sectionDiff.section }
        } label: {
            VStack(spacing: 2) {
                Text(verbatim: sectionDiff.section.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isSelected ? Color.primary : .secondary)
                Text(verbatim: sectionDiff.differenceCount == 0 ? "Same" : "\(sectionDiff.differenceCount) diff")
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(sectionDiff.differenceCount == 0 ? Color.green : .orange)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color(.secondarySystemBackground) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isSelected ? Color.accentColor : Color(.separator), lineWidth: isSelected ? 1.5 : 0.5)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(verbatim: sectionDiff.accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct ReplayDiffNavigator: View {
    let differenceCount: Int
    let focusedDifferenceIndex: Int?
    let onFocusDifference: (Int) -> Void

    var body: some View {
        HStack(spacing: 12) {
            if differenceCount == 0 {
                Label(verbatim: "Identical", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Label {
                    Text(verbatim: positionText)
                        .monospacedDigit()
                } icon: {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 8)
            if differenceCount > 0 {
                navigationButton(symbolName: "chevron.up", accessibilityLabel: "Previous difference", offset: -1)
                navigationButton(symbolName: "chevron.down", accessibilityLabel: "Next difference", offset: 1)
            }
        }
        .font(.footnote.weight(.semibold))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var positionText: String {
        let differenceNoun = differenceCount == 1 ? "difference" : "differences"
        guard let focusedDifferenceIndex else { return "\(differenceCount) \(differenceNoun)" }
        return "\(focusedDifferenceIndex + 1) of \(differenceCount) \(differenceNoun)"
    }

    private func navigationButton(symbolName: String, accessibilityLabel: String, offset: Int) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            onFocusDifference(offset)
        } label: {
            Image(systemName: symbolName)
                .font(.subheadline.weight(.bold))
                .frame(width: 34, height: 30)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(verbatim: accessibilityLabel)
    }
}
