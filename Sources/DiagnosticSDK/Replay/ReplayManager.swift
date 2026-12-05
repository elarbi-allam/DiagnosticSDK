import Foundation
import Combine

public enum ReplayError: LocalizedError {
    case emptyTrace

    public var errorDescription: String? {
        switch self {
        case .emptyTrace:
            return "Replay activation failed: trace has no screens."
        }
    }
}

/// Central replay session state shared by history UI, replay configuration tab, and the network interception layer.
@MainActor
public final class ReplayManager: ObservableObject {
    public static let shared = ReplayManager()

    @Published public private(set) var isReplayActive = false
    @Published public private(set) var matchingRules: ReplayMatchingRules
    @Published public private(set) var disabledInteractionIDs: Set<String> = []
    @Published public private(set) var activeTrace: SessionTrace?
    @Published public private(set) var activeReplayTraceFileId: String?
    @Published private(set) var restorationFailure: ReplayRestorationFailure?

    nonisolated static func traceTitle(ofTraceFileID traceFileID: String?) -> String? {
        traceFileID.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent }
    }

    nonisolated static func traceFileName(ofTraceFileID traceFileID: String?) -> String? {
        traceFileID.map { URL(fileURLWithPath: $0).lastPathComponent }
    }

    private var activeTraceFileName: String? {
        Self.traceFileName(ofTraceFileID: activeReplayTraceFileId)
    }

    private let persistenceStore: ReplayPersistenceStore
    private let serveJournal: ReplayServeJournal
    private let networkingStateSubject = CurrentValueSubject<ReplayNetworkingState, Never>(.inactive)
    private let traceFileWritingQueue = DispatchQueue(label: "com.diagnosticsdk.replay.traceFileWriting", qos: .utility)
    private var replayedTrace: SessionTrace?
    private var activeTraceFilePassword: String?

    private init(
        persistenceStore: ReplayPersistenceStore = ReplayPersistenceStore(),
        serveJournal: ReplayServeJournal = .shared
    ) {
        self.persistenceStore = persistenceStore
        self.serveJournal = serveJournal
        self.matchingRules = persistenceStore.matchingRules(forTraceFileName: nil)
        publishNetworkingState()
    }

    public func activate(with trace: SessionTrace, traceFileId: String? = nil) throws {
        try activate(with: trace, traceFileId: traceFileId, traceFilePassword: nil)
    }

    func activate(with trace: SessionTrace, traceFileId: String?, traceFilePassword: String?) throws {
        guard !trace.screens.isEmpty else { throw ReplayError.emptyTrace }

        serveJournal.reset()
        let traceFileName = Self.traceFileName(ofTraceFileID: traceFileId)
        activeReplayTraceFileId = traceFileId
        activeTraceFilePassword = traceFilePassword
        matchingRules = persistenceStore.matchingRules(forTraceFileName: traceFileName)
        disabledInteractionIDs = traceFileName.map(persistenceStore.disabledInteractionIDs(forTraceFileName:)) ?? []
        replaceActiveTrace(with: trace)
        isReplayActive = true
        restorationFailure = nil
        persistenceStore.activeTraceFileName = traceFileName
        recordReplayUse()
        publishNetworkingState()
    }

    func reportRestorationFailure(_ failure: ReplayRestorationFailure) {
        restorationFailure = failure
    }

    func recordReplayUse() {
        guard isReplaySessionRunning else { return }
        persistenceStore.lastReplayUseDate = Date()
    }

    public func deactivate() {
        serveJournal.reset()
        activeTrace = nil
        replayedTrace = nil
        activeReplayTraceFileId = nil
        activeTraceFilePassword = nil
        disabledInteractionIDs = []
        isReplayActive = false
        matchingRules = persistenceStore.matchingRules(forTraceFileName: nil)
        persistenceStore.activeTraceFileName = nil
        publishNetworkingState()
    }

    func forgetReplaySettings(ofTraceFileIDs traceFileIDs: [String]) {
        traceFileIDs.compactMap(Self.traceFileName(ofTraceFileID:)).forEach(persistenceStore.forgetReplaySettings(ofTraceFileName:))
    }

    public func setInteractionEnabled(_ interactionID: String, isEnabled: Bool) {
        setInteractionsEnabled([interactionID], isEnabled: isEnabled)
    }

    public func setInteractionsEnabled(_ interactionIDs: Set<String>, isEnabled: Bool) {
        if isEnabled {
            disabledInteractionIDs.subtract(interactionIDs)
        } else {
            disabledInteractionIDs.formUnion(interactionIDs)
        }
        if let activeTraceFileName {
            persistenceStore.setDisabledInteractionIDs(disabledInteractionIDs, forTraceFileName: activeTraceFileName)
        }
        publishNetworkingState()
    }

    public func setSection(_ section: ReplayMatchingSection, isCompared: Bool) {
        updateMatchingRules { $0.setSection(section, isCompared: isCompared) }
    }

    public func ignore(_ ignoredField: ReplayIgnoredField) {
        updateMatchingRules { $0.ignoredFields.insert(ignoredField) }
    }

    public func stopIgnoring(_ ignoredField: ReplayIgnoredField) {
        updateMatchingRules { $0.ignoredFields.remove(ignoredField) }
    }

    public func setBasePath(_ basePath: String, of endpoint: ReplayEndpoint) {
        updateMatchingRules { $0.setBasePath(basePath, of: endpoint) }
    }

    public func setServesMatchesInSequence(_ servesMatchesInSequence: Bool) {
        updateMatchingRules { $0.servesMatchesInSequence = servesMatchesInSequence }
    }

    func originalInteraction(withID interactionID: String) -> NetworkInteraction? {
        activeTrace?.interaction(withID: interactionID)
    }

    func responseOverride(forInteractionID interactionID: String) -> ReplayResponseOverride? {
        activeTrace?.responseOverrides?[interactionID]
    }

    public func setResponseOverride(_ responseOverride: ReplayResponseOverride?, forInteractionID interactionID: String) {
        guard let activeTrace else { return }
        updateActiveTraceFile(with: activeTrace.settingResponseOverride(responseOverride, forInteractionID: interactionID))
    }

    public func removeAllResponseOverrides() {
        guard let activeTrace, activeTrace.hasResponseOverrides else { return }
        updateActiveTraceFile(with: activeTrace.removingResponseOverrides())
    }

    private func updateActiveTraceFile(with updatedTrace: SessionTrace) {
        replaceActiveTrace(with: updatedTrace)
        publishNetworkingState()
        guard let activeReplayTraceFileId else { return }
        let traceFileURL = URL(fileURLWithPath: activeReplayTraceFileId)
        let traceFilePassword = activeTraceFilePassword
        traceFileWritingQueue.async {
            do {
                try SessionTraceFileWriter.overwriteTraceFile(at: traceFileURL, with: updatedTrace, password: traceFilePassword)
            } catch {
                print("❌ [DiagnosticSDK] Failed to save response changes to \(traceFileURL.lastPathComponent): \(error.localizedDescription)")
            }
        }
    }

    private func replaceActiveTrace(with trace: SessionTrace) {
        let replayedTrace = trace.applyingResponseOverrides()
        ReplayMatchEngine.shared.prepareCandidatesInBackground(for: replayedTrace)
        self.replayedTrace = replayedTrace
        activeTrace = trace
    }

    private func updateMatchingRules(_ update: (inout ReplayMatchingRules) -> Void) {
        update(&matchingRules)
        persistenceStore.setMatchingRules(matchingRules, forTraceFileName: activeTraceFileName)
        publishNetworkingState()
    }

    private func publishNetworkingState() {
        let state = networkingState
        ReplayStateMirror.current.update(state)
        networkingStateSubject.send(state)
    }

    var networkingState: ReplayNetworkingState {
        ReplayNetworkingState(
            isReplayActive: isReplayActive,
            activeTrace: replayedTrace,
            disabledInteractionIDs: disabledInteractionIDs,
            matchingRules: matchingRules
        )
    }
}

extension ReplayManager: ReplaySessionStatusProviding {

    var isReplaySessionRunning: Bool {
        Self.isRunning(isReplayActive: isReplayActive, activeTrace: activeTrace)
    }

    var replaySessionRunningPublisher: AnyPublisher<Bool, Never> {
        Publishers.CombineLatest($isReplayActive, $activeTrace)
            .map { isReplayActive, activeTrace in
                Self.isRunning(isReplayActive: isReplayActive, activeTrace: activeTrace)
            }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .eraseToAnyPublisher()
    }

    var replayNetworkingStatePublisher: AnyPublisher<ReplayNetworkingState, Never> {
        networkingStateSubject
            .receive(on: RunLoop.main)
            .eraseToAnyPublisher()
    }

    nonisolated private static func isRunning(isReplayActive: Bool, activeTrace: SessionTrace?) -> Bool {
        isReplayActive && activeTrace != nil
    }
}

