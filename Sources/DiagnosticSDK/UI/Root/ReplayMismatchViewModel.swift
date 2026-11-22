import Foundation
import Combine

struct ReplayMismatchTarget: Identifiable, Equatable {
    let liveInteractionID: String

    var id: String { liveInteractionID }
}

enum ReplayRuleScopeChoice: CaseIterable {
    case thisEndpoint
    case everywhere

    var title: String {
        switch self {
        case .thisEndpoint: return "This endpoint"
        case .everywhere: return "Everywhere"
        }
    }

    var symbolName: String {
        switch self {
        case .thisEndpoint: return "pin.fill"
        case .everywhere: return "globe"
        }
    }
}

@MainActor
final class ReplayMismatchViewModel: ObservableObject {
    @Published private(set) var comparisons: [ReplayCandidateComparison] = []
    @Published private(set) var unavailableRecordings: [ReplayUnavailableRecording] = []
    @Published private(set) var selectedRecordedInteractionID: String?
    @Published var ruleScopeChoice: ReplayRuleScopeChoice = .thisEndpoint
    @Published private(set) var matchResolutionCount = 0

    let liveInteractionID: String
    let liveEndpoint: ReplayEndpoint?

    private let replayManager: ReplayManager
    private let diagnoser: ReplayLiveSessionDiagnoser
    private let serveJournal: ReplayServeJournal
    private let liveInteraction: NetworkInteraction?
    private var stateCancellable: AnyCancellable?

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

    func ignore(_ difference: ReplayFieldDifference) {
        guard let recordedEndpoint = selectedComparison.flatMap({ ReplayRequestDescription(recordedRequest: $0.recordedInteraction.request)?.endpoint }) else { return }
        let scope: ReplayRuleScope = ruleScopeChoice == .everywhere ? .everywhere : .endpoint(recordedEndpoint)
        replayManager.ignore(ReplayIgnoredField(section: difference.section, fieldPattern: difference.fieldPattern, scope: scope))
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
