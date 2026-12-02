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

    // UI writes these flags; networking core reads them to decide replay behavior.
    @Published public var isReplayActive: Bool = false {
        didSet { publishNetworkingState() }
    }
    @Published public private(set) var matchingRules: ReplayMatchingRules {
        didSet {
            persistenceStore.matchingRules = matchingRules
            publishNetworkingState()
        }
    }
    @Published public var disabledInteractionIDs: Set<String> = [] {
        didSet {
            if let activeTraceFileName {
                persistenceStore.setDisabledInteractionIDs(disabledInteractionIDs, forTraceFileName: activeTraceFileName)
            }
            publishNetworkingState()
        }
    }

    /// Active trace loaded from selected history JSON.
    @Published public var activeTrace: SessionTrace? {
        didSet { publishNetworkingState() }
    }

    /// Identifier of the trace file used for the current replay session (history selection / deletion logic).
    @Published public var activeReplayTraceFileId: String? {
        didSet {
            persistenceStore.activeTraceFileName = activeTraceFileName
        }
    }

    @Published private(set) var restorationFailure: ReplayRestorationFailure?

    nonisolated static func traceTitle(ofTraceFileID traceFileID: String?) -> String? {
        traceFileID.map { URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent }
    }

    private var activeTraceFileName: String? {
        activeReplayTraceFileId.map { URL(fileURLWithPath: $0).lastPathComponent }
    }

    private let persistenceStore: ReplayPersistenceStore
    private let serveJournal: ReplayServeJournal

    private init(
        persistenceStore: ReplayPersistenceStore = ReplayPersistenceStore(),
        serveJournal: ReplayServeJournal = .shared
    ) {
        self.persistenceStore = persistenceStore
        self.serveJournal = serveJournal
        self.matchingRules = persistenceStore.matchingRules
        publishNetworkingState()
    }

    public func activate(with trace: SessionTrace, traceFileId: String? = nil) throws {
        guard !trace.screens.isEmpty else { throw ReplayError.emptyTrace }

        serveJournal.reset()
        activeReplayTraceFileId = traceFileId
        disabledInteractionIDs = activeTraceFileName.map { persistenceStore.disabledInteractionIDs(forTraceFileName: $0) } ?? []
        activeTrace = trace
        isReplayActive = true
        restorationFailure = nil
    }

    func reportRestorationFailure(_ failure: ReplayRestorationFailure) {
        restorationFailure = failure
    }

    public func deactivate() {
        resetReplayState()
    }

    public func setInteractionEnabled(_ interactionID: String, isEnabled: Bool) {
        if isEnabled {
            disabledInteractionIDs.remove(interactionID)
        } else {
            disabledInteractionIDs.insert(interactionID)
        }
    }

    public func setInteractionsEnabled(_ interactionIDs: Set<String>, isEnabled: Bool) {
        if isEnabled {
            disabledInteractionIDs.subtract(interactionIDs)
        } else {
            disabledInteractionIDs.formUnion(interactionIDs)
        }
    }

    public func setSection(_ section: ReplayMatchingSection, isCompared: Bool) {
        matchingRules.setSection(section, isCompared: isCompared)
    }

    public func ignore(_ ignoredField: ReplayIgnoredField) {
        matchingRules.ignoredFields.insert(ignoredField)
    }

    public func stopIgnoring(_ ignoredField: ReplayIgnoredField) {
        matchingRules.ignoredFields.remove(ignoredField)
    }

    public func setBasePath(_ basePath: String, of endpoint: ReplayEndpoint) {
        matchingRules.setBasePath(basePath, of: endpoint)
    }

    public func setServesMatchesInSequence(_ servesMatchesInSequence: Bool) {
        matchingRules.servesMatchesInSequence = servesMatchesInSequence
    }

    private func resetReplayState() {
        serveJournal.reset()
        activeTrace = nil
        activeReplayTraceFileId = nil
        disabledInteractionIDs = []
        isReplayActive = false
    }

    private func publishNetworkingState() {
        ReplayStateMirror.current.update(networkingState)
    }

    var networkingState: ReplayNetworkingState {
        ReplayNetworkingState(
            isReplayActive: isReplayActive,
            activeTrace: activeTrace,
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
        Publishers.CombineLatest4($isReplayActive, $activeTrace, $disabledInteractionIDs, $matchingRules)
            .map { isReplayActive, activeTrace, disabledInteractionIDs, matchingRules in
                ReplayNetworkingState(
                    isReplayActive: isReplayActive,
                    activeTrace: activeTrace,
                    disabledInteractionIDs: disabledInteractionIDs,
                    matchingRules: matchingRules
                )
            }
            .receive(on: RunLoop.main)
            .eraseToAnyPublisher()
    }

    nonisolated private static func isRunning(isReplayActive: Bool, activeTrace: SessionTrace?) -> Bool {
        isReplayActive && activeTrace != nil
    }
}

