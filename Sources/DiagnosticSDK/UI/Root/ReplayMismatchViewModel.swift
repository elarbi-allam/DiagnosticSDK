import Foundation
import Combine

struct ReplayMismatchTarget: Identifiable, Equatable {
    let liveInteractionID: String
    let queuedLiveInteractionIDs: [String]

    init(liveInteractionID: String, queuedLiveInteractionIDs: [String] = []) {
        self.liveInteractionID = liveInteractionID
        self.queuedLiveInteractionIDs = queuedLiveInteractionIDs
    }

    var id: String { liveInteractionID }
}

enum ReplayMismatchUndo: Equatable {
    case exclusiveServing(disabledRecordingIDs: Set<String>)
    case ignoredFields([ReplayIgnoredField])

    var message: String {
        switch self {
        case .exclusiveServing:
            return "Other recordings turned off"
        case .ignoredFields(let ignoredFields):
            guard ignoredFields.count == 1, let ignoredField = ignoredFields.first else { return "\(ignoredFields.count) fields ignored" }
            return "\(ignoredField.fieldPattern) ignored"
        }
    }

    var systemImage: String {
        switch self {
        case .exclusiveServing: return "checkmark.circle"
        case .ignoredFields: return "eye.slash"
        }
    }
}

@MainActor
final class ReplayMismatchViewModel: ObservableObject {
    @Published private(set) var comparisons: [ReplayCandidateComparison] = []
    @Published private(set) var unavailableRecordings: [ReplayUnavailableRecording] = []
    @Published private(set) var selectedRecordedInteractionID: String?
    @Published private(set) var matchResolutionCount = 0
    @Published private(set) var pendingUndo: ReplayMismatchUndo?
    @Published private(set) var undoOfferCount = 0
    @Published private(set) var liveInteractionID: String
    @Published private(set) var liveEndpoint: ReplayEndpoint?
    @Published private(set) var liveInteraction: NetworkInteraction?
    @Published private(set) var remainingQueuedLiveInteractionIDs: [String] = []

    let recordingOrigin: ComparedInteractionOrigin

    private let queuedLiveInteractionIDs: [String]
    private let store: DiagnosticSessionStore
    private let replayManager: ReplayManager
    private let diagnoser: ReplayLiveSessionDiagnoser
    private let serveJournal: ReplayServeJournal
    private var stateCancellable: AnyCancellable?
    private var undoExpiryTask: Task<Void, Never>?

    init(
        target: ReplayMismatchTarget,
        store: DiagnosticSessionStore = .shared,
        replayManager: ReplayManager = .shared,
        diagnoser: ReplayLiveSessionDiagnoser = ReplayLiveSessionDiagnoser(),
        serveJournal: ReplayServeJournal = .shared
    ) {
        self.liveInteractionID = target.liveInteractionID
        self.queuedLiveInteractionIDs = target.queuedLiveInteractionIDs
        self.store = store
        self.replayManager = replayManager
        self.diagnoser = diagnoser
        self.serveJournal = serveJournal
        self.recordingOrigin = .activeReplayRecording(replayManager: replayManager)
        loadLiveInteraction(withID: target.liveInteractionID)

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
        ignore([difference], scopeChoice: scopeChoice)
    }

    func ignoreAllBlockingDifferences(scopeChoice: ReplayRuleScopeChoice) {
        guard let selectedComparison else { return }
        ignore(selectedComparison.blockingDifferences, scopeChoice: scopeChoice)
    }

    var otherRecordingCount: Int {
        max(comparisons.count - 1, 0)
    }

    func serveExclusively(_ comparison: ReplayCandidateComparison) {
        let otherRecordingIDs = Set(comparisons.map(\.id)).subtracting([comparison.id])
        guard !otherRecordingIDs.isEmpty else { return }
        selectedRecordedInteractionID = comparison.id
        replayManager.setInteractionsEnabled(otherRecordingIDs, isEnabled: false)
        offerUndo(.exclusiveServing(disabledRecordingIDs: otherRecordingIDs))
    }

    func undo() {
        switch pendingUndo {
        case .exclusiveServing(let disabledRecordingIDs):
            replayManager.setInteractionsEnabled(disabledRecordingIDs, isEnabled: true)
        case .ignoredFields(let ignoredFields):
            ignoredFields.forEach(replayManager.stopIgnoring)
        case nil:
            return
        }
        commitUndo()
    }

    func commitUndo() {
        undoExpiryTask?.cancel()
        undoExpiryTask = nil
        pendingUndo = nil
    }

    func stopIgnoring(_ difference: ReplayFieldDifference) {
        guard let ignoringRule = difference.ignoringRule else { return }
        replayManager.stopIgnoring(ignoringRule)
    }

    func showNextQueuedLiveInteraction() {
        guard let nextLiveInteractionID = remainingQueuedLiveInteractionIDs.first else { return }
        commitUndo()
        loadLiveInteraction(withID: nextLiveInteractionID)
        selectedRecordedInteractionID = nil
        reloadComparisons(in: replayManager.networkingState)
    }

    private func ignore(_ differences: [ReplayFieldDifference], scopeChoice: ReplayRuleScopeChoice) {
        guard
            !differences.isEmpty,
            let recordedEndpoint = selectedComparison.flatMap({ ReplayRequestDescription(recordedRequest: $0.recordedInteraction.request)?.endpoint })
        else { return }
        let scope: ReplayRuleScope = scopeChoice == .everywhere ? .everywhere : .endpoint(recordedEndpoint)
        let ignoredFields = differences.map { ReplayIgnoredField(section: $0.section, fieldPattern: $0.fieldPattern, scope: scope) }
        ignoredFields.forEach(replayManager.ignore)
        offerUndo(.ignoredFields(ignoredFields))
    }

    private func offerUndo(_ undo: ReplayMismatchUndo) {
        commitUndo()
        pendingUndo = undo
        undoOfferCount += 1
        undoExpiryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: DiagnosticUndoToast.undoWindowNanoseconds)
            guard !Task.isCancelled else { return }
            self?.commitUndo()
        }
    }

    private func loadLiveInteraction(withID interactionID: String) {
        liveInteractionID = interactionID
        liveInteraction = store.getInteraction(byId: interactionID)
        liveEndpoint = liveInteraction.flatMap { ReplayRequestDescription(recordedRequest: $0.request)?.endpoint }
    }

    private var queuedLiveInteractionIDsFollowingCurrent: [String] {
        guard let currentIndex = queuedLiveInteractionIDs.firstIndex(of: liveInteractionID) else { return queuedLiveInteractionIDs }
        return Array(queuedLiveInteractionIDs[(currentIndex + 1)...] + queuedLiveInteractionIDs[..<currentIndex])
    }

    private func isAlmostReplayed(_ liveInteractionID: String, in state: ReplayNetworkingState) -> Bool {
        guard let liveInteraction = store.getInteraction(byId: liveInteractionID) else { return false }
        let comparisons = diagnoser.comparisons(for: liveInteraction, in: state)
        return !comparisons.isEmpty && !comparisons.contains(where: \.isMatching)
    }

    private func reloadComparisons(in state: ReplayNetworkingState) {
        remainingQueuedLiveInteractionIDs = queuedLiveInteractionIDsFollowingCurrent.filter { isAlmostReplayed($0, in: state) }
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
