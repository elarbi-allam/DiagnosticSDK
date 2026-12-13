import SwiftUI
import Combine

@MainActor
final class ReplayConfigurationViewModel: ObservableObject {
    @Published private(set) var isReplayActive = false
    @Published private(set) var traceTitle: String?
    @Published private(set) var restorationFailureExplanation: String?
    @Published private(set) var sectionRules: [ReplaySectionRule] = []
    @Published private(set) var servesMatchesInSequence = false
    @Published private(set) var records: [ReplayRecordItem] = [] {
        didSet { reloadRecordSummaries() }
    }
    @Published var recordFilter: ReplayRecordFilter = .all {
        didSet { reloadVisibleRecordGroups() }
    }
    @Published private(set) var visibleRecordGroups: [ReplayRecordGroup] = []
    @Published private(set) var isLoadingRecords = false
    @Published private(set) var replayableRecordCount = 0
    @Published private(set) var endpointRuleGroups: [ReplayEndpointRuleGroup] = []
    @Published var endpointRulesTarget: ReplayEndpointRulesTarget?
    @Published var mismatchTarget: ReplayMismatchTarget?
    @Published var fieldPickerSection: ReplayMatchingSection?
    @Published var responseEditorTarget: ReplayResponseEditorTarget?
    @Published private(set) var modifiedResponseCount = 0
    @Published private(set) var almostReplayedLiveInteractionIDs: [String] = []

    private let replayManager: ReplayManager
    private let store: DiagnosticSessionStore
    private let serveJournal: ReplayServeJournal
    private let matchEngine: ReplayMatchEngine
    private let liveSessionDiagnoser: ReplayLiveSessionDiagnoser
    private var replayState: ReplayNetworkingState = .inactive
    private var servedCountsByInteractionID: [String: Int] = [:]
    private var recordingCatalog = ReplayRecordingCatalogContent.empty
    private var recordingCatalogTask: Task<Void, Never>?
    private var recordCountsByFilter: [ReplayRecordFilter: Int] = [:]
    private static let recordsReloadCoalescingInterval: DispatchQueue.SchedulerTimeType.Stride = .milliseconds(150)

    private let recordsReloadRequests = PassthroughSubject<Void, Never>()
    private var cataloguedTraceIdentity: ReplayTraceIdentity?
    private var cataloguedMatchingRules: ReplayMatchingRules?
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
        loadCurrentState()
        bindState()
    }

    func recordCount(for filter: ReplayRecordFilter) -> Int {
        recordCountsByFilter[filter] ?? 0
    }

    func comparableReference(of record: ReplayRecordItem) -> ComparableInteractionReference {
        let recordedInteractionsByID = recordingCatalog.interactionsByID
        return ComparableInteractionReference(
            interactionID: record.id,
            origin: .activeReplayRecording(replayManager: replayManager),
            payload: { recordedInteractionsByID[record.id] }
        )
    }

    func stopReplay() {
        replayManager.deactivate()
    }

    var matchingSettingsSummary: String {
        let comparedSectionTitles = sectionRules.filter(\.isCompared).map { $0.section.title.lowercased() }
        return (["Compares method, path"] + comparedSectionTitles).joined(separator: ", ")
    }

    func fixAlmostReplayedRequests() {
        guard let firstAlmostReplayedLiveInteractionID = almostReplayedLiveInteractionIDs.first else { return }
        showMismatch(ofLiveInteractionID: firstAlmostReplayedLiveInteractionID)
    }

    private func showMismatch(ofLiveInteractionID liveInteractionID: String) {
        mismatchTarget = ReplayMismatchTarget(liveInteractionID: liveInteractionID, queuedLiveInteractionIDs: almostReplayedLiveInteractionIDs)
    }

    func editResponse(of record: ReplayRecordItem) {
        responseEditorTarget = ReplayResponseEditorTarget(interactionID: record.id)
    }

    func restoreOriginalResponse(of record: ReplayRecordItem) {
        replayManager.setResponseOverride(nil, forInteractionID: record.id)
    }

    func restoreOriginalSession() {
        replayManager.removeAllResponseOverrides()
    }

    func setSection(_ section: ReplayMatchingSection, isCompared: Bool) {
        replayManager.setSection(section, isCompared: isCompared)
    }

    func stopIgnoring(_ ignoredField: ReplayIgnoredField) {
        replayManager.stopIgnoring(ignoredField)
    }

    func setServesMatchesInSequence(_ servesMatchesInSequence: Bool) {
        replayManager.setServesMatchesInSequence(servesMatchesInSequence)
    }

    func setInteractionEnabled(_ interactionID: String, isEnabled: Bool) {
        replayManager.setInteractionEnabled(interactionID, isEnabled: isEnabled)
    }

    func open(_ record: ReplayRecordItem) {
        guard record.state.unavailability == nil else { return }
        if let latestMissedLiveInteractionID = record.state.latestMissedLiveInteractionID {
            showMismatch(ofLiveInteractionID: latestMissedLiveInteractionID)
        } else {
            endpointRulesTarget = ReplayEndpointRulesTarget(endpoint: record.endpoint, recordedInteraction: recordingCatalog.interactionsByID[record.id])
        }
    }

    func openRules(of endpointRuleGroup: ReplayEndpointRuleGroup) {
        endpointRulesTarget = ReplayEndpointRulesTarget(
            endpoint: endpointRuleGroup.endpoint,
            recordedInteraction: recordingCatalog.entries.first { $0.endpoint == endpointRuleGroup.endpoint }?.interaction
        )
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

    func ignoreEverywhere(_ fieldPattern: String, in section: ReplayMatchingSection) {
        replayManager.ignore(everywhereRule(for: fieldPattern, in: section))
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

    private func loadCurrentState() {
        replayState = replayManager.networkingState
        servedCountsByInteractionID = serveJournal.servedCountsByInteractionID
        traceTitle = ReplayManager.traceTitle(ofTraceFileID: replayManager.activeReplayTraceFileId)
        reloadReplayState()
    }

    private func bindState() {
        replayManager.replayNetworkingStatePublisher
            .sink { [weak self] replayState in
                self?.replayState = replayState
                self?.reloadReplayState()
            }
            .store(in: &cancellables)

        replayManager.$activeReplayTraceFileId
            .map(ReplayManager.traceTitle(ofTraceFileID:))
            .receive(on: RunLoop.main)
            .sink { [weak self] traceTitle in
                self?.traceTitle = traceTitle
            }
            .store(in: &cancellables)

        replayManager.$restorationFailure
            .map { restorationFailure in
                restorationFailure.flatMap { failure in
                    ReplayManager.traceTitle(ofTraceFileID: failure.traceFileName).map(failure.explanation(traceTitle:))
                }
            }
            .receive(on: RunLoop.main)
            .sink { [weak self] restorationFailureExplanation in
                self?.restorationFailureExplanation = restorationFailureExplanation
            }
            .store(in: &cancellables)

        serveJournal.servedCountsPublisher
            .sink { [weak self] servedCounts in
                self?.servedCountsByInteractionID = servedCounts
                self?.recordsReloadRequests.send()
            }
            .store(in: &cancellables)

        NotificationCenter.default
            .publisher(for: .diagnosticSessionStoreDidUpdate)
            .sink { [weak self] _ in
                self?.recordsReloadRequests.send()
            }
            .store(in: &cancellables)

        recordsReloadRequests
            .debounce(for: Self.recordsReloadCoalescingInterval, scheduler: DispatchQueue.main)
            .sink { [weak self] in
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
                ignoredFields: replayState.matchingRules.ignoredFields(in: section).filter { $0.scope == .everywhere }
            )
        }
        servesMatchesInSequence = replayState.matchingRules.servesMatchesInSequence
        modifiedResponseCount = replayManager.activeTrace?.responseOverrides?.count ?? 0
        endpointRuleGroups = ReplayEndpointRuleSummary.groups(of: replayState.matchingRules)
        reloadRecordingCatalogIfNeeded()
        reloadRecords()
    }

    private func reloadRecordingCatalogIfNeeded() {
        let traceIdentity = replayState.activeTrace.map(ReplayTraceIdentity.init(trace:))
        guard traceIdentity != cataloguedTraceIdentity || replayState.matchingRules != cataloguedMatchingRules else { return }

        if traceIdentity != cataloguedTraceIdentity {
            recordingCatalog = .empty
            isLoadingRecords = traceIdentity != nil
        }
        cataloguedTraceIdentity = traceIdentity
        cataloguedMatchingRules = replayState.matchingRules
        recordingCatalogTask?.cancel()
        guard let trace = replayState.activeTrace else { return }

        let rules = replayState.matchingRules
        let matchEngine = matchEngine
        recordingCatalogTask = Task { [weak self] in
            let recordingCatalog = await Task.detached(priority: .userInitiated) {
                ReplayRecordingCatalogContent(trace: trace, rules: rules, matchEngine: matchEngine)
            }.value
            guard !Task.isCancelled, let self else { return }
            self.recordingCatalog = recordingCatalog
            self.isLoadingRecords = false
            self.reloadRecords()
        }
    }

    private func reloadRecords() {
        guard replayState.activeTrace != nil else {
            records = []
            almostReplayedLiveInteractionIDs = []
            return
        }

        let completedLiveRequests = store.makeCompletedLiveRequests()
        let liveSessionDiagnosis = liveSessionDiagnoser.diagnose(completedLiveRequests, in: replayState)
        let refreshedAlmostReplayedLiveInteractionIDs = liveSessionDiagnosis.liveInteractionIDs(
            of: .missed,
            orderedAs: completedLiveRequests.map(\.interaction.id).reversed()
        )
        if refreshedAlmostReplayedLiveInteractionIDs != almostReplayedLiveInteractionIDs {
            almostReplayedLiveInteractionIDs = refreshedAlmostReplayedLiveInteractionIDs
        }
        records = recordingCatalog.entries.map { entry in
            makeRecordItem(from: entry, state: recordState(of: entry.interaction, liveSessionDiagnosis: liveSessionDiagnosis))
        }
    }

    private func reloadRecordSummaries() {
        recordCountsByFilter = Dictionary(uniqueKeysWithValues: ReplayRecordFilter.allCases.map { filter in
            (filter, records.filter { filter.includes($0.state) }.count)
        })
        replayableRecordCount = records.filter { $0.state.unavailability == nil }.count
        reloadVisibleRecordGroups()
    }

    private func reloadVisibleRecordGroups() {
        visibleRecordGroups = ReplayRecordGroup.consecutiveGroups(of: records.filter { recordFilter.includes($0.state) })
    }

    private func recordState(
        of interaction: NetworkInteraction,
        liveSessionDiagnosis: ReplayLiveSessionDiagnosis
    ) -> ReplayRecordState {
        let interactionID = interaction.id
        let availability = ReplayRecordingAvailability(of: interaction)
        guard availability.isReplayable else { return .unavailable(availability) }
        let latestMissedLiveInteractionID = liveSessionDiagnosis.latestMissedLiveInteractionIDByRecordedID[interactionID]
        if let servedCount = servedCountsByInteractionID[interactionID] {
            return .served(count: servedCount, latestMissedLiveInteractionID: latestMissedLiveInteractionID)
        }
        if let latestMissedLiveInteractionID {
            return .missed(liveInteractionID: latestMissedLiveInteractionID)
        }
        return .waiting
    }

    private func makeRecordItem(from entry: ReplayRecordingEntry, state: ReplayRecordState) -> ReplayRecordItem {
        ReplayRecordItem(
            id: entry.interaction.id,
            displayName: entry.displayName,
            endpoint: entry.endpoint,
            groupIndex: entry.groupIndex,
            isEquivalentToPreviousRecord: entry.isEquivalentToPreviousEntry,
            state: state,
            isEnabled: !replayState.disabledInteractionIDs.contains(entry.interaction.id),
            isResponseModified: replayManager.responseOverride(forInteractionID: entry.interaction.id) != nil,
            recordedAt: entry.interaction.startedAt,
            recordedResponseStatus: entry.interaction.response?.status
        )
    }
}

private struct ReplayRecordingCatalogContent {
    static let empty = ReplayRecordingCatalogContent(entries: [], interactionsByID: [:])

    let entries: [ReplayRecordingEntry]
    let interactionsByID: [String: NetworkInteraction]

    init(trace: SessionTrace, rules: ReplayMatchingRules, matchEngine: ReplayMatchEngine) {
        let recordedDescriptionsByInteractionID = matchEngine.recordedDescriptionsByInteractionID(in: trace)
        let entries = ReplayRecordingCatalog.entries(
            of: trace.screens.flatMap(\.networkInteractions).filter { $0.response != nil },
            rules: rules,
            describedBy: { recordedDescriptionsByInteractionID[$0.id] }
        )
        self.init(
            entries: entries,
            interactionsByID: Dictionary(entries.map { ($0.interaction.id, $0.interaction) }, uniquingKeysWith: { firstInteraction, _ in firstInteraction })
        )
    }

    private init(entries: [ReplayRecordingEntry], interactionsByID: [String: NetworkInteraction]) {
        self.entries = entries
        self.interactionsByID = interactionsByID
    }
}
