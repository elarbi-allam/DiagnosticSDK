import SwiftUI
import Combine

@MainActor
final class ReplayConfigurationViewModel: ObservableObject {
    @Published private(set) var isReplayActive = false
    @Published private(set) var traceTitle: String?
    @Published private(set) var sectionRules: [ReplaySectionRule] = []
    @Published private(set) var records: [ReplayRecordItem] = []
    @Published var recordFilter: ReplayRecordFilter = .all
    @Published var selectedInteractionDetails: NetworkInteraction?
    @Published var mismatchTarget: ReplayMismatchTarget?
    @Published var fieldPickerSection: ReplayMatchingSection?

    private let replayManager: ReplayManager
    private let store: DiagnosticSessionStore
    private let serveJournal: ReplayServeJournal
    private let matchEngine: ReplayMatchEngine
    private let liveSessionDiagnoser: ReplayLiveSessionDiagnoser
    private var replayState: ReplayNetworkingState = .inactive
    private var servedCountsByInteractionID: [String: Int] = [:]
    private var cancellables = Set<AnyCancellable>()

    init(
        replayManager: ReplayManager = .shared,
        store: DiagnosticSessionStore = .shared,
        serveJournal: ReplayServeJournal = .shared,
        matchEngine: ReplayMatchEngine = .shared
    ) {
        self.replayManager = replayManager
        self.store = store
        self.serveJournal = serveJournal
        self.matchEngine = matchEngine
        self.liveSessionDiagnoser = ReplayLiveSessionDiagnoser(matchEngine: matchEngine)
        bindState()
    }

    var visibleRecords: [ReplayRecordItem] {
        records.filter { recordFilter.includes($0.state) }
    }

    func recordCount(for filter: ReplayRecordFilter) -> Int {
        records.filter { filter.includes($0.state) }.count
    }

    var replayableRecordCount: Int {
        records.filter { $0.state != .unavailable }.count
    }

    func stopReplay() {
        replayManager.deactivate()
    }

    func setSection(_ section: ReplayMatchingSection, isCompared: Bool) {
        replayManager.setSection(section, isCompared: isCompared)
    }

    func stopIgnoring(_ ignoredField: ReplayIgnoredField) {
        replayManager.stopIgnoring(ignoredField)
    }

    func setInteractionEnabled(_ interactionID: String, isEnabled: Bool) {
        replayManager.setInteractionEnabled(interactionID, isEnabled: isEnabled)
    }

    func open(_ record: ReplayRecordItem) {
        if case .missed(let liveInteractionID) = record.state {
            mismatchTarget = ReplayMismatchTarget(liveInteractionID: liveInteractionID)
        } else {
            selectedInteractionDetails = record.originalInteraction
        }
    }

    func fieldOccurrences(in section: ReplayMatchingSection) -> [ReplayFieldOccurrence] {
        guard let trace = replayState.activeTrace else { return [] }
        let ignoredEverywherePatterns = Set(
            replayState.matchingRules.ignoredFields(in: section)
                .filter { $0.scope == .everywhere }
                .map(\.fieldPattern)
        )
        return ReplayFieldCatalog.occurrences(
            in: section,
            of: matchEngine.replayableCandidates(in: trace),
            including: ignoredEverywherePatterns
        )
    }

    func isIgnoredEverywhere(_ fieldPattern: String, in section: ReplayMatchingSection) -> Bool {
        replayState.matchingRules.ignoredFields.contains(everywhereRule(for: fieldPattern, in: section))
    }

    func toggleIgnoredEverywhere(_ fieldPattern: String, in section: ReplayMatchingSection) {
        let rule = everywhereRule(for: fieldPattern, in: section)
        if isIgnoredEverywhere(fieldPattern, in: section) {
            replayManager.stopIgnoring(rule)
        } else {
            replayManager.ignore(rule)
        }
    }

    private func everywhereRule(for fieldPattern: String, in section: ReplayMatchingSection) -> ReplayIgnoredField {
        ReplayIgnoredField(section: section, fieldPattern: fieldPattern, scope: .everywhere)
    }

    private func bindState() {
        replayManager.replayNetworkingStatePublisher
            .sink { [weak self] replayState in
                self?.replayState = replayState
                self?.reloadReplayState()
            }
            .store(in: &cancellables)

        replayManager.$activeReplayTraceFileId
            .map { traceFileID in
                traceFileID.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent }
            }
            .receive(on: RunLoop.main)
            .sink { [weak self] traceTitle in
                self?.traceTitle = traceTitle
            }
            .store(in: &cancellables)

        serveJournal.servedCountsPublisher
            .sink { [weak self] servedCounts in
                self?.servedCountsByInteractionID = servedCounts
                self?.reloadRecords()
            }
            .store(in: &cancellables)

        NotificationCenter.default
            .publisher(for: .diagnosticSessionStoreDidUpdate)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.reloadRecords()
            }
            .store(in: &cancellables)
    }

    private func reloadReplayState() {
        isReplayActive = replayState.isReplayActive && replayState.activeTrace != nil
        sectionRules = ReplayMatchingSection.allCases.map { section in
            ReplaySectionRule(
                section: section,
                isCompared: replayState.matchingRules.isCompared(section),
                ignoredFields: replayState.matchingRules.ignoredFields(in: section)
            )
        }
        reloadRecords()
    }

    private func reloadRecords() {
        guard let trace = replayState.activeTrace else {
            records = []
            return
        }

        let liveSessionDiagnosis = liveSessionDiagnoser.diagnose(store.makeCompletedLiveRequests(), in: replayState)
        let replayableInteractionIDs = Set(matchEngine.replayableCandidates(in: trace).map(\.interaction.id))

        records = trace.screens
            .flatMap(\.networkInteractions)
            .filter { $0.response != nil }
            .sorted { $0.startedAt < $1.startedAt }
            .map { interaction in
                makeRecordItem(
                    from: interaction,
                    state: recordState(
                        of: interaction.id,
                        isReplayable: replayableInteractionIDs.contains(interaction.id),
                        liveSessionDiagnosis: liveSessionDiagnosis
                    )
                )
            }
    }

    private func recordState(
        of interactionID: String,
        isReplayable: Bool,
        liveSessionDiagnosis: ReplayLiveSessionDiagnosis
    ) -> ReplayRecordState {
        guard isReplayable else { return .unavailable }
        if let servedCount = servedCountsByInteractionID[interactionID] {
            return .served(count: servedCount)
        }
        if let liveInteractionID = liveSessionDiagnosis.latestMissedLiveInteractionIDByRecordedID[interactionID] {
            return .missed(liveInteractionID: liveInteractionID)
        }
        return .waiting
    }

    private func makeRecordItem(from interaction: NetworkInteraction, state: ReplayRecordState) -> ReplayRecordItem {
        let requestURL = URL(string: interaction.request.url)
        let urlComponents = requestURL.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
        let endpoint = ReplayEndpoint(method: interaction.request.method, path: urlComponents?.path ?? "")

        return ReplayRecordItem(
            id: interaction.id,
            method: endpoint.method,
            hostAndPath: (requestURL?.host ?? "") + endpoint.path,
            queryLine: urlComponents?.percentEncodedQuery.flatMap { $0.isEmpty ? nil : $0 },
            state: state,
            isEnabled: !replayState.disabledInteractionIDs.contains(interaction.id),
            originalInteraction: interaction
        )
    }
}
