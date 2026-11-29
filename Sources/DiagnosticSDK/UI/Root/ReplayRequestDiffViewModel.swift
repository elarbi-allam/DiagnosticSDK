import Foundation
import Combine

struct ReplayDiffFocus: Equatable {
    let rowIndex: Int
    let requestNumber: Int
}

@MainActor
final class ReplayRequestDiffViewModel: ObservableObject {
    @Published private(set) var sectionDiffs: [ReplaySectionDiff] = []
    @Published private(set) var isComputingDiff = true
    @Published private(set) var focus: ReplayDiffFocus?
    @Published private(set) var focusedDifferenceIndex: Int?
    @Published var selectedSection: ReplayDiffSection = .body {
        didSet {
            guard selectedSection != oldValue else { return }
            focusFirstDifference()
        }
    }

    init(liveRequest: RequestDetails, recordedRequest: RequestDetails) {
        Task { [weak self] in
            let sectionDiffs = await Task.detached(priority: .userInitiated) {
                ReplayRequestDiffer.sectionDiffs(live: liveRequest, recorded: recordedRequest)
            }.value
            self?.show(sectionDiffs)
        }
    }

    var selectedSectionDiff: ReplaySectionDiff? {
        sectionDiffs.first { $0.section == selectedSection }
    }

    var totalDifferenceCount: Int {
        sectionDiffs.reduce(0) { $0 + $1.differenceCount }
    }

    func focusDifference(offsetBy offset: Int) {
        guard let selectedSectionDiff, selectedSectionDiff.differenceCount > 0 else { return }
        let differenceCount = selectedSectionDiff.differenceCount
        let targetIndex = focusedDifferenceIndex.map { ($0 + offset + differenceCount) % differenceCount } ?? (offset < 0 ? differenceCount - 1 : 0)
        focusedDifferenceIndex = targetIndex
        focus = ReplayDiffFocus(
            rowIndex: selectedSectionDiff.differenceStartRowIndices[targetIndex],
            requestNumber: (focus?.requestNumber ?? 0) + 1
        )
    }

    private func focusFirstDifference() {
        focusedDifferenceIndex = nil
        focus = nil
        focusDifference(offsetBy: 0)
    }

    private func show(_ computedSectionDiffs: [ReplaySectionDiff]) {
        sectionDiffs = computedSectionDiffs
        isComputingDiff = false
        let firstSectionWithDifferences = computedSectionDiffs.first { $0.differenceCount > 0 }?.section ?? .body
        if firstSectionWithDifferences == selectedSection {
            focusFirstDifference()
        } else {
            selectedSection = firstSectionWithDifferences
        }
    }
}
