import Foundation
import Combine

struct ReplayMismatchTarget: Identifiable, Equatable {
    let liveInteractionID: String

    var id: String { liveInteractionID }
}

struct ReplayExclusiveServingUndo: Equatable {
    let disabledRecordingIDs: Set<String>
}

@MainActor
final class ReplayMismatchViewModel: ObservableObject {
    @Published private(set) var comparisons: [ReplayCandidateComparison] = []
    @Published private(set) var unavailableRecordings: [ReplayUnavailableRecording] = []
    @Published private(set) var selectedRecordedInteractionID: String?
    @Published private(set) var matchResolutionCount = 0
    @Published private(set) var exclusivelyServedRecordingUndo: ReplayExclusiveServingUndo?

    let liveInteractionID: String
    let liveEndpoint: ReplayEndpoint?
    let liveInteraction: NetworkInteraction?
    let recordingOrigin: ComparedInteractionOrigin

    private let replayManager: ReplayManager
    private let diagnoser: ReplayLiveSessionDiagnoser
    private let serveJournal: ReplayServeJournal
    private var stateCancellable: AnyCancellable?
    private var exclusiveServingUndoExpiryTask: Task<Void, Never>?

    init(
        target: ReplayMismatchTarget,
        store: DiagnosticSessionStore = .shared,
        replayManager: ReplayManager = .shared,
        diagnoser: ReplayLiveSessionDiagnoser = ReplayLiveSessionDiagnoser(),
        serveJournal: ReplayServeJournal = .shared
    ) {
        self.liveInteractionID = target.liveInteractionID
        self.replayManager = replayManager
        self.diagnoser = diagnoser
        self.serveJournal = serveJournal
        self.liveInteraction = store.getInteraction(byId: target.liveInteractionID)
        self.recordingOrigin = .activeReplayRecording(replayManager: replayManager)
        self.liveEndpoint = liveInteraction.flatMap { ReplayRequestDescription(recordedRequest: $0.request)?.endpoint }

        reloadComparisons(in: replayManager.networkingState)
        stateCancellable = replayManager.replayNetworkingStatePublisher
            .sink { [weak self] state in
                self?.reloadComparisons(in: state)
            }
    }

    var selectedComparison: ReplayCandidateComparison? {
        comparisons.first { $0.id == selectedRecordedInteractionID } ?? comparisons.first
    }

    var selectedComparisonPosition: Int {
        selectedComparison.flatMap { selected in comparisons.firstIndex { $0.id == selected.id } }.map { $0 + 1 } ?? 0
    }

    func servedCount(of comparison: ReplayCandidateComparison) -> Int {
        serveJournal.servedCountsByInteractionID[comparison.recordedInteraction.id] ?? 0
    }

    var hasSeveralComparisons: Bool {
        comparisons.count > 1
    }

    func showComparison(offsetBy offset: Int) {
        guard let selectedComparison, let selectedIndex = comparisons.firstIndex(where: { $0.id == selectedComparison.id }) else { return }
        let targetIndex = (selectedIndex + offset + comparisons.count) % comparisons.count
        selectedRecordedInteractionID = comparisons[targetIndex].id
    }

    func ignore(_ difference: ReplayFieldDifference, scopeChoice: ReplayRuleScopeChoice) {
        guard let recordedEndpoint = selectedComparison.flatMap({ ReplayRequestDescription(recordedRequest: $0.recordedInteraction.request)?.endpoint }) else { return }
        let scope: ReplayRuleScope = scopeChoice == .everywhere ? .everywhere : .endpoint(recordedEndpoint)
        replayManager.ignore(ReplayIgnoredField(section: difference.section, fieldPattern: difference.fieldPattern, scope: scope))
    }

    var otherRecordingCount: Int {
        max(comparisons.count - 1, 0)
    }

    func serveExclusively(_ comparison: ReplayCandidateComparison) {
        commitExclusiveServing()
        let otherRecordingIDs = Set(comparisons.map(\.id)).subtracting([comparison.id])
        guard !otherRecordingIDs.isEmpty else { return }
        selectedRecordedInteractionID = comparison.id
        replayManager.setInteractionsEnabled(otherRecordingIDs, isEnabled: false)
        exclusivelyServedRecordingUndo = ReplayExclusiveServingUndo(disabledRecordingIDs: otherRecordingIDs)
        exclusiveServingUndoExpiryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: DiagnosticUndoToast.undoWindowNanoseconds)
            guard !Task.isCancelled else { return }
            self?.commitExclusiveServing()
        }
    }

    func undoExclusiveServing() {
        guard let exclusivelyServedRecordingUndo else { return }
        replayManager.setInteractionsEnabled(exclusivelyServedRecordingUndo.disabledRecordingIDs, isEnabled: true)
        commitExclusiveServing()
    }

    func commitExclusiveServing() {
        exclusiveServingUndoExpiryTask?.cancel()
        exclusiveServingUndoExpiryTask = nil
        exclusivelyServedRecordingUndo = nil
    }

    func stopIgnoring(_ difference: ReplayFieldDifference) {
        guard let ignoringRule = difference.ignoringRule else { return }
        replayManager.stopIgnoring(ignoringRule)
    }

    private func reloadComparisons(in state: ReplayNetworkingState) {
        guard let liveInteraction else {
            comparisons = []
            unavailableRecordings = []
            return
        }
        let wasSelectedComparisonMatching = selectedComparison?.isMatching
        let previouslySelectedRecordedInteractionID = selectedComparison?.id
        comparisons = diagnoser.comparisons(for: liveInteraction, in: state)
        unavailableRecordings = comparisons.isEmpty ? diagnoser.unavailableRecordings(for: liveInteraction, in: state) : []
        if wasSelectedComparisonMatching == false, selectedComparison?.id == previouslySelectedRecordedInteractionID, selectedComparison?.isMatching == true {
            matchResolutionCount += 1
        }
        if selectedRecordedInteractionID == nil || !comparisons.contains(where: { $0.id == selectedRecordedInteractionID }) {
            selectedRecordedInteractionID = comparisons.first?.id
        }
    }
}
