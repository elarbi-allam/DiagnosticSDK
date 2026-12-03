import Foundation
import Combine

struct LiveSessionShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

@MainActor
final class LiveSessionViewModel: ObservableObject {
    @Published private(set) var snapshot: DiagnosticSessionSnapshot
    @Published var searchText: String = ""
    @Published var filters = TraceListFilters()
    @Published private(set) var filteringResult: TraceListFilteringResult
    @Published private(set) var isClearUndoAvailable = false
    @Published var shareItem: LiveSessionShareItem?
    @Published var exportErrorMessage: String?
    @Published var historySaveResultMessage: String?
    @Published private(set) var replayDiagnosis: ReplayLiveSessionDiagnosis = .empty
    @Published var isShowingMissedReplaysOnly = false
    @Published var mismatchTarget: ReplayMismatchTarget?
    
    private var updateCancellable: AnyCancellable?
    private var replayStateCancellable: AnyCancellable?
    private var filteringCancellable: AnyCancellable?
    private var storeSnapshot: DiagnosticSessionSnapshot
    private var clearedBeforeDate: Date?
    private var clearedBeforeDateBeforePendingClear: Date?
    private var pendingClearTask: Task<Void, Never>?
    private var replayState: ReplayNetworkingState = .inactive
    private let replayDiagnoser = ReplayLiveSessionDiagnoser()
    private let refreshQueue = DispatchQueue(label: "com.diagnosticsdk.livesession.refresh", qos: .userInitiated)
    
    init(store: DiagnosticSessionStore = .shared, replayManager: ReplayManager = .shared) {
        self.store = store
        let initialSnapshot = store.makeSnapshot()
        self.storeSnapshot = initialSnapshot
        self.snapshot = initialSnapshot
        self.filteringResult = TraceSessionListFiltering.filteringResult(
            of: initialSnapshot,
            searchText: "",
            filters: TraceListFilters(),
            interactionPayload: store.getInteraction(byId:)
        )
        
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
        }
    }
    
    private let store: DiagnosticSessionStore
    
    private func refresh() {
        let store = store
        let isReplayActive = replayState.isReplayActive
        refreshQueue.async { [weak self] in
            let refreshedSnapshot = store.makeSnapshot()
            let completedLiveRequests = isReplayActive ? store.makeCompletedLiveRequests() : []
            DispatchQueue.main.async {
                guard let self else { return }
                let visibleLiveRequests = completedLiveRequests.filter { self.isVisible(startedAt: $0.interaction.startedAt) }
                self.apply(refreshedSnapshot, self.replayDiagnoser.diagnose(visibleLiveRequests, in: self.replayState))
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
    
    private func isVisible(startedAt: Date) -> Bool {
        clearedBeforeDate.map { startedAt >= $0 } ?? true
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
    
    func showMismatch(ofInteractionID interactionID: String) {
        mismatchTarget = ReplayMismatchTarget(liveInteractionID: interactionID)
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
    
    var totalRequests: Int {
        snapshot.screens.reduce(into: 0) { $0 += $1.interactions.count }
    }
    
    var availableHosts: [String] {
        filteringResult.availableHosts
    }
    
    var hasActiveSearchOrFilters: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || filters.hasActiveFilters || isShowingMissedReplaysOnly
    }
    
    func resetSearchAndFilters() {
        searchText = ""
        filters = TraceListFilters()
        isShowingMissedReplaysOnly = false
    }
    
    func exportCurrentSession() {
        commitPendingClear()
        store.exportSessionForSharing { [weak self] exportedURL in
            guard let exportedURL else { return }
            self?.shareItem = LiveSessionShareItem(url: exportedURL)
        }
    }
    
    func saveCurrentSessionToHistory() {
        commitPendingClear()
        store.saveSessionToHistory { [weak self] savedURL in
            self?.historySaveResultMessage = savedURL.map { "Session saved to history as \($0.lastPathComponent)." }
                ?? "The session could not be saved to history."
        }
    }
    
    func exportReadableReport(format: SessionReportFormat) {
        commitPendingClear()
        exportErrorMessage = nil
        store.exportSessionReport(format: format) { [weak self] reportURL in
            guard let reportURL else {
                self?.exportErrorMessage = "The readable report could not be created."
                return
            }
            self?.shareItem = LiveSessionShareItem(url: reportURL)
        }
    }
    
    func exportCurrentSessionSafely(password: String) {
        commitPendingClear()
        exportErrorMessage = nil
        store.exportSessionSafely(password: password) { [weak self] exportedURL in
            guard let exportedURL else {
                self?.exportErrorMessage = "Safe export failed. Check password and try again."
                return
            }
            self?.shareItem = LiveSessionShareItem(url: exportedURL)
        }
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
