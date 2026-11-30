import Foundation
import Combine

struct InteractionDiffFocus: Equatable {
    let rowIndex: Int
    let requestNumber: Int
}

@MainActor
final class InteractionDiffViewModel: ObservableObject {
    @Published private(set) var comparison: InteractionComparison
    @Published private(set) var sectionDiffs: [InteractionSectionDiff] = []
    @Published private(set) var isComputingDiff = true
    @Published private(set) var focus: InteractionDiffFocus?
    @Published private(set) var focusedDifferenceIndex: Int?
    @Published var selectedPart: InteractionDiffPart = .request {
        didSet {
            guard selectedPart != oldValue else { return }
            selectedSection = firstSectionShowingDifferences(in: selectedPart)
        }
    }
    @Published var selectedSection: InteractionDiffSection = .url {
        didSet {
            guard selectedSection != oldValue else { return }
            focusFirstDifference()
        }
    }

    private var diffComputationTask: Task<Void, Never>?

    init(comparison: InteractionComparison) {
        self.comparison = comparison
        computeDiff(selectingFirstDifference: true)
    }

    var visibleSectionDiffs: [InteractionSectionDiff] {
        sectionDiffs.filter { $0.section.part == selectedPart }
    }

    var selectedSectionDiff: InteractionSectionDiff? {
        sectionDiffs.first { $0.section == selectedSection }
    }

    func differenceCount(in part: InteractionDiffPart) -> Int {
        sectionDiffs.filter { $0.section.part == part }.reduce(0) { $0 + $1.differenceCount }
    }

    func swapSides() {
        comparison = comparison.swapped
        computeDiff(selectingFirstDifference: false)
    }

    func focusDifference(offsetBy offset: Int) {
        guard let selectedSectionDiff, selectedSectionDiff.differenceCount > 0 else { return }
        let differenceCount = selectedSectionDiff.differenceCount
        let targetIndex = focusedDifferenceIndex.map { ($0 + offset + differenceCount) % differenceCount } ?? (offset < 0 ? differenceCount - 1 : 0)
        focusedDifferenceIndex = targetIndex
        focus = InteractionDiffFocus(
            rowIndex: selectedSectionDiff.differenceStartRowIndices[targetIndex],
            requestNumber: (focus?.requestNumber ?? 0) + 1
        )
    }

    private func computeDiff(selectingFirstDifference: Bool) {
        diffComputationTask?.cancel()
        isComputingDiff = sectionDiffs.isEmpty
        let comparison = comparison
        diffComputationTask = Task { [weak self] in
            let sectionDiffs = await Task.detached(priority: .userInitiated) {
                InteractionDiffer.sectionDiffs(top: comparison.top.interaction, bottom: comparison.bottom.interaction)
            }.value
            guard !Task.isCancelled else { return }
            self?.show(sectionDiffs, selectingFirstDifference: selectingFirstDifference)
        }
    }

    private func show(_ computedSectionDiffs: [InteractionSectionDiff], selectingFirstDifference: Bool) {
        sectionDiffs = computedSectionDiffs
        isComputingDiff = false
        guard selectingFirstDifference else {
            focusFirstDifference()
            return
        }
        let firstPartWithDifferences = InteractionDiffPart.allCases.first { differenceCount(in: $0) > 0 } ?? .request
        let firstSection = firstSectionShowingDifferences(in: firstPartWithDifferences)
        if firstPartWithDifferences == selectedPart && firstSection == selectedSection {
            focusFirstDifference()
        } else {
            selectedPart = firstPartWithDifferences
            selectedSection = firstSection
        }
    }

    private func firstSectionShowingDifferences(in part: InteractionDiffPart) -> InteractionDiffSection {
        let sectionsOfPart = sectionDiffs.filter { $0.section.part == part }
        return sectionsOfPart.first { $0.differenceCount > 0 }?.section
            ?? sectionsOfPart.first?.section
            ?? InteractionDiffSection.allCases.first { $0.part == part } ?? .url
    }

    private func focusFirstDifference() {
        focusedDifferenceIndex = nil
        focus = nil
        focusDifference(offsetBy: 0)
    }
}
