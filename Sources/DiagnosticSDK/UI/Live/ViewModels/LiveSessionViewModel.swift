import Foundation
import Combine

struct LiveSessionShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

@MainActor
final class LiveSessionViewModel: ObservableObject {
    @Published private(set) var snapshot = DiagnosticSessionSnapshot.empty
    @Published private(set) var hasLoadedSnapshot = false
    @Published var searchText: String = ""
    @Published var filters = TraceListFilters()
    @Published private(set) var filteringResult = TraceListFilteringResult.empty
    @Published private(set) var isClearUndoAvailable = false
    @Published var shareItem: LiveSessionShareItem?
    @Published var archiveRequest: SessionArchiveRequest?
    @Published var exportErrorMessage: String?
    @Published var historySaveResultMessage: String?
    @Published private(set) var isExporting = false
    @Published private(set) var isTipsCardVisible: Bool
    @Published private(set) var replayDiagnosis: ReplayLiveSessionDiagnosis = .empty
    @Published var isShowingMissedReplaysOnly = false
    @Published var mismatchTarget: ReplayMismatchTarget?
    
    private var updateCancellable: AnyCancellable?
    private var replayStateCancellable: AnyCancellable?
    private var filteringCancellable: AnyCancellable?
    private var storeSnapshot = DiagnosticSessionSnapshot.empty
    private var clearedBeforeDate: Date?
    private var clearedBeforeDateBeforePendingClear: Date?
    private var pendingClearTask: Task<Void, Never>?
    private var replayState: ReplayNetworkingState = .inactive
    private let replayDiagnoser = ReplayLiveSessionDiagnoser()
    private let refreshQueue = DispatchQueue(label: "com.diagnosticsdk.livesession.refresh", qos: .userInitiated)
    
    private static let tipsDismissedDefaultsKey = "com.diagnosticsdk.tips.dismissed"
    private let userDefaults: UserDefaults

    init(store: DiagnosticSessionStore = .shared, replayManager: ReplayManager = .shared, userDefaults: UserDefaults = .standard) {
        self.store = store
        self.userDefaults = userDefaults
        self.isTipsCardVisible = !userDefaults.bool(forKey: Self.tipsDismissedDefaultsKey)
        
        updateCancellable = NotificationCenter.default
            .publisher(for: .diagnosticSessionStoreDidUpdate)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.refresh()
            }
        
        replayStateCancellable = replayManager.replayNetworkingStatePublisher
            .sink { [weak self] replayState in
                self?.replayState = replayState
                self?.refresh()
            }
        
        filteringCancellable = TraceSessionListFiltering.filteringResultPublisher(
            snapshots: $snapshot.map(Optional.some).eraseToAnyPublisher(),
            searchTexts: $searchText.eraseToAnyPublisher(),
            filters: $filters.eraseToAnyPublisher(),
            interactionPayload: { [store] interactionID in store.getInteraction(byId: interactionID) }
        )
        .sink { [weak self] filteringResult in
            self?.filteringResult = filteringResult
            self?.hasLoadedSnapshot = true
        }
        refresh()
    }
    
    private let store: DiagnosticSessionStore
    
    private func refresh() {
        let store = store
        let replayState = replayState
        let replayDiagnoser = replayDiagnoser
        let clearedBeforeDate = clearedBeforeDate
        refreshQueue.async { [weak self] in
            let refreshedSnapshot = store.makeSnapshot()
            let visibleLiveRequests = replayState.isReplayActive
                ? store.makeCompletedLiveRequests().filter { liveRequest in
                    clearedBeforeDate.map { liveRequest.interaction.startedAt >= $0 } ?? true
                }
                : []
            let refreshedReplayDiagnosis = replayDiagnoser.diagnose(visibleLiveRequests, in: replayState)
            DispatchQueue.main.async {
                self?.apply(refreshedSnapshot, refreshedReplayDiagnosis)
            }
        }
    }
    
    private func apply(_ refreshedSnapshot: DiagnosticSessionSnapshot, _ refreshedReplayDiagnosis: ReplayLiveSessionDiagnosis) {
        storeSnapshot = refreshedSnapshot
        updateDisplayedSnapshot()
        if refreshedReplayDiagnosis != replayDiagnosis {
            replayDiagnosis = refreshedReplayDiagnosis
        }
        if replayDiagnosis.count(of: .missed) == 0, isShowingMissedReplaysOnly {
            isShowingMissedReplaysOnly = false
        }
    }
    
    private func updateDisplayedSnapshot() {
        let displayedSnapshot = clearedBeforeDate.map(storeSnapshot.keepingInteractions(startedFrom:)) ?? storeSnapshot
        if displayedSnapshot != snapshot {
            snapshot = displayedSnapshot
        }
    }
    
    var isReplayDiagnosisAvailable: Bool {
        replayState.isReplayActive && replayState.activeTrace != nil
    }
    
    func replaySource(ofInteractionID interactionID: String) -> ReplayLiveRequestSource? {
        replayDiagnosis.sourcesByLiveInteractionID[interactionID]
    }
    
    func comparableReference(ofInteractionID interactionID: String) -> ComparableInteractionReference {
        let store = store
        return ComparableInteractionReference(
            interactionID: interactionID,
            origin: .live,
            payload: { store.getInteraction(byId: interactionID) }
        )
    }
    
    func replayedRecordingDate(ofInteractionID interactionID: String) -> Date? {
        replayDiagnosis.replayedRecordingDatesByLiveInteractionID[interactionID]
    }
    
    func toggleMissedReplaysFilter() {
        isShowingMissedReplaysOnly.toggle()
    }
    
    var almostReplayedCount: Int {
        replayDiagnosis.count(of: .missed)
    }

    func showMismatch(ofInteractionID interactionID: String) {
        let queuedLiveInteractionIDs = replaySource(ofInteractionID: interactionID) == .missed ? almostReplayedInteractionIDs : []
        mismatchTarget = ReplayMismatchTarget(liveInteractionID: interactionID, queuedLiveInteractionIDs: queuedLiveInteractionIDs)
    }

    func fixAlmostReplayedRequests() {
        guard let firstAlmostReplayedInteractionID = almostReplayedInteractionIDs.first else { return }
        showMismatch(ofInteractionID: firstAlmostReplayedInteractionID)
    }

    private var almostReplayedInteractionIDs: [String] {
        replayDiagnosis.liveInteractionIDs(of: .missed, orderedAs: snapshot.screens.displayedInteractionIDs)
    }
    
    var filteredScreens: [DiagnosticSessionSnapshot.Screen] {
        let screens = filteringResult.matchingScreens
        guard isShowingMissedReplaysOnly else { return screens }
        return screens.compactMap { screen in
            let missedInteractions = screen.interactions.filter { replaySource(ofInteractionID: $0.id) == .missed }
            guard !missedInteractions.isEmpty else { return nil }
            return DiagnosticSessionSnapshot.Screen(
                id: screen.id,
                name: screen.name,
                enteredAt: screen.enteredAt,
                exitedAt: screen.exitedAt,
                interactions: missedInteractions
            )
        }
    }
    
    var discardedBodiesMessage: String? {
        let discardedBodyCount = snapshot.discardedBodyCount
        guard discardedBodyCount > 0 else { return nil }
        let budget = CapturedBodyPresentation.formattedByteCount(DiagnosticConfiguration.current.captureLimits.sessionBodyByteBudget)
        let bodies = discardedBodyCount == 1 ? "1 body" : "\(discardedBodyCount) bodies"
        return "\(bodies) removed to stay within the \(budget) memory budget. These requests can't be replayed."
    }

    var totalRequests: Int {
        snapshot.screens.reduce(into: 0) { $0 += $1.interactions.count }
    }

    var requestCountTitle: String {
        TraceSessionListFiltering.requestCountTitle(visibleScreens: filteredScreens, totalCount: totalRequests, isFiltered: hasActiveSearchOrFilters)
    }
    
    var availableHosts: [String] {
        filteringResult.availableHosts
    }
    
    var hasActiveSearchOrFilters: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || filters.hasActiveFilters || isShowingMissedReplaysOnly
    }
    
    func dismissTips() {
        userDefaults.set(true, forKey: Self.tipsDismissedDefaultsKey)
        isTipsCardVisible = false
    }

    func resetSearchAndFilters() {
        searchText = ""
        filters = TraceListFilters()
        isShowingMissedReplaysOnly = false
    }
    
    func exportCurrentSession() {
        beginExport()
        store.exportSessionForSharing { [weak self] exportedURL in
            self?.finishExport(sharing: exportedURL, failureMessage: "The session could not be exported.")
        }
    }
    
    func saveCurrentSessionToHistory() {
        beginExport()
        store.saveSessionToHistory { [weak self] savedURL in
            guard let self else { return }
            self.isExporting = false
            self.historySaveResultMessage = savedURL.map { savedURL in
                (["Session saved to history as \(savedURL.lastPathComponent)."] + [self.discardedBodiesMessage].compactMap { $0 })
                    .joined(separator: " ")
            } ?? "The session could not be saved to history."
        }
    }
    
    func exportReadableReport(format: SessionReportFormat) {
        beginExport()
        store.exportSessionReport(format: format) { [weak self] reportURL in
            self?.finishExport(sharing: reportURL, failureMessage: "The readable report could not be created.")
        }
    }
    
    func exportCurrentSessionSafely(password: String) {
        beginExport()
        store.exportSessionSafely(password: password) { [weak self] exportedURL in
            self?.finishExport(sharing: exportedURL, failureMessage: "The encrypted export could not be created.")
        }
    }

    func shareArchive() {
        commitPendingClear()
        archiveRequest = .withEveryScreenshot
    }

    private func beginExport() {
        commitPendingClear()
        exportErrorMessage = nil
        isExporting = true
    }

    private func finishExport(sharing exportedURL: URL?, failureMessage: String) {
        isExporting = false
        guard let exportedURL else {
            exportErrorMessage = failureMessage
            return
        }
        shareItem = LiveSessionShareItem(url: exportedURL)
    }
    
    func clearCurrentSession() {
        commitPendingClear()
        clearedBeforeDateBeforePendingClear = clearedBeforeDate
        clearedBeforeDate = Date()
        isClearUndoAvailable = true
        updateDisplayedSnapshot()
        refresh()
        pendingClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: DiagnosticUndoToast.undoWindowNanoseconds)
            guard !Task.isCancelled else { return }
            self?.commitPendingClear()
        }
    }
    
    func undoClear() {
        guard isClearUndoAvailable else { return }
        pendingClearTask?.cancel()
        pendingClearTask = nil
        clearedBeforeDate = clearedBeforeDateBeforePendingClear
        isClearUndoAvailable = false
        updateDisplayedSnapshot()
        refresh()
    }
    
    func commitPendingClear() {
        guard isClearUndoAvailable, let clearedBeforeDate else { return }
        pendingClearTask?.cancel()
        pendingClearTask = nil
        isClearUndoAvailable = false
        store.clearCurrentSessionContent(startedBefore: clearedBeforeDate)
    }
}
