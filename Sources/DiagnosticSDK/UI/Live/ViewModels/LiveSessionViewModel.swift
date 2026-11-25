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
    @Published var statusFilter: TraceHTTPStatusFilter = .all
    @Published var methodFilter: TraceHTTPMethodFilter = .all
    @Published var shareItem: LiveSessionShareItem?
    @Published var exportErrorMessage: String?
    @Published var historySaveResultMessage: String?
    @Published private(set) var replayDiagnosis: ReplayLiveSessionDiagnosis = .empty
    @Published var isShowingMissedReplaysOnly = false
    @Published var mismatchTarget: ReplayMismatchTarget?
    
    private var updateCancellable: AnyCancellable?
    private var replayStateCancellable: AnyCancellable?
    private var replayState: ReplayNetworkingState = .inactive
    private let replayDiagnoser = ReplayLiveSessionDiagnoser()
    private let refreshQueue = DispatchQueue(label: "com.diagnosticsdk.livesession.refresh", qos: .userInitiated)
    
    init(store: DiagnosticSessionStore = .shared, replayManager: ReplayManager = .shared) {
        self.store = store
        self.snapshot = store.makeSnapshot()
        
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
                self.apply(refreshedSnapshot, self.replayDiagnoser.diagnose(completedLiveRequests, in: self.replayState))
            }
        }
    }
    
    private func apply(_ refreshedSnapshot: DiagnosticSessionSnapshot, _ refreshedReplayDiagnosis: ReplayLiveSessionDiagnosis) {
        if refreshedSnapshot != snapshot {
            snapshot = refreshedSnapshot
        }
        if refreshedReplayDiagnosis != replayDiagnosis {
            replayDiagnosis = refreshedReplayDiagnosis
        }
        if replayDiagnosis.count(of: .missed) == 0, isShowingMissedReplaysOnly {
            isShowingMissedReplaysOnly = false
        }
    }
    
    var isReplayDiagnosisAvailable: Bool {
        replayState.isReplayActive && replayState.activeTrace != nil
    }
    
    func replaySource(ofInteractionID interactionID: String) -> ReplayLiveRequestSource? {
        replayDiagnosis.sourcesByLiveInteractionID[interactionID]
    }
    
    func toggleMissedReplaysFilter() {
        isShowingMissedReplaysOnly.toggle()
    }
    
    func showMismatch(ofInteractionID interactionID: String) {
        mismatchTarget = ReplayMismatchTarget(liveInteractionID: interactionID)
    }
    
    var filteredScreens: [DiagnosticSessionSnapshot.Screen] {
        let screens = TraceSessionListFiltering.filteredScreens(
            snapshot: snapshot,
            searchText: searchText,
            statusFilter: statusFilter,
            methodFilter: methodFilter
        )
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
    
    func exportCurrentSession() {
        store.saveSessionToHistory { [weak self] exportedURL in
            guard let exportedURL else { return }
            self?.shareItem = LiveSessionShareItem(url: exportedURL)
        }
    }
    
    func saveCurrentSessionToHistory() {
        store.saveSessionToHistory { [weak self] savedURL in
            self?.historySaveResultMessage = savedURL.map { "Session saved to history as \($0.lastPathComponent)." }
                ?? "The session could not be saved to history."
        }
    }
    
    func exportReadableReport(format: SessionReportFormat) {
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
        store.clearCurrentSessionContent()
    }
}
