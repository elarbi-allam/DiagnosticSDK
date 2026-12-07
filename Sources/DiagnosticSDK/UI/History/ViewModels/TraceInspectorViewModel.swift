import Foundation
import Combine

private struct PreparedTrace: @unchecked Sendable {
    let interactionIndex: [String: NetworkInteraction]
    let snapshot: DiagnosticSessionSnapshot
    let filteringResult: TraceListFilteringResult

    init(trace: SessionTrace, searchText: String, filters: TraceListFilters) {
        let interactionIndex = TraceSessionFileLoader.interactionIndex(from: trace)
        let snapshot = DiagnosticSessionSnapshot(sessionTrace: trace)
        self.interactionIndex = interactionIndex
        self.snapshot = snapshot
        self.filteringResult = TraceSessionListFiltering.filteringResult(
            of: snapshot,
            searchText: searchText,
            filters: filters,
            interactionPayload: { interactionIndex[$0] }
        )
    }
}

@MainActor
final class TraceInspectorViewModel: ObservableObject {
    @Published private(set) var snapshot: DiagnosticSessionSnapshot?
    @Published private(set) var interactionIndex: [String: NetworkInteraction] = [:]
    /// True until the first decode attempt finishes (initially true so the UI shows a spinner before `onAppear`).
    @Published private(set) var isLoading = true
    @Published private(set) var errorMessage: String?
    @Published private(set) var needsPassword = false
    @Published private(set) var isViewingDecryptedSafeTrace = false
    @Published private(set) var isUnlocking = false
    @Published private(set) var unlockErrorMessage: String?
    @Published private(set) var passwordPromptRequestID = 0
    
    @Published var searchText: String = ""
    @Published var filters = TraceListFilters()
    @Published private(set) var filteringResult = TraceListFilteringResult.empty
    
    private let fileURL: URL
    private let interactionIndexForFiltering = LockedValue<[String: NetworkInteraction]>([:])
    private var filteringCancellable: AnyCancellable?
    private var encryptedWrapper: SecureTraceWrapper?
    private var hasLoadedInitialData = false
    private var unlockAttemptCounter = 0
    
    init(fileURL: URL) {
        self.fileURL = fileURL
        filteringCancellable = TraceSessionListFiltering.filteringResultPublisher(
            snapshots: $snapshot.eraseToAnyPublisher(),
            searchTexts: $searchText.eraseToAnyPublisher(),
            filters: $filters.eraseToAnyPublisher(),
            interactionPayload: { [interactionIndexForFiltering] interactionID in interactionIndexForFiltering.value[interactionID] }
        )
        .sink { [weak self] filteringResult in
            self?.filteringResult = filteringResult
        }
    }
    
    func loadIfNeeded() {
        guard !hasLoadedInitialData else { return }
        hasLoadedInitialData = true
        load()
    }
    
    func load() {
        isLoading = true
        errorMessage = nil
        needsPassword = false
        isViewingDecryptedSafeTrace = false
        isUnlocking = false
        unlockErrorMessage = nil
        passwordPromptRequestID = 0
        encryptedWrapper = nil
        snapshot = nil
        interactionIndex = [:]
        
        let url = fileURL
        let searchText = searchText
        let filters = filters
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result: Result<TraceSessionFileLoader.DecodedTraceContent, Error> = Result {
                try TraceSessionFileLoader.decodeTraceContent(from: url)
            }
            let preparedTrace: PreparedTrace?
            if case .success(.plain(let trace)) = result {
                preparedTrace = PreparedTrace(trace: trace, searchText: searchText, filters: filters)
            } else {
                preparedTrace = nil
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.isLoading = false
                switch result {
                case .success(let content):
                    switch content {
                    case .plain:
                        if let preparedTrace { self.apply(preparedTrace) }
                    case .encrypted(let wrapper):
                        self.encryptedWrapper = wrapper
                        self.unlockErrorMessage = nil
                        self.requestPasswordPrompt()
                    }
                case .failure(let error):
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }
    
    func unlockEncryptedTrace(password: String) {
        guard let wrapper = encryptedWrapper, !isUnlocking else { return }
        unlockAttemptCounter += 1
        let attemptID = unlockAttemptCounter
        
        needsPassword = false
        isLoading = true
        isUnlocking = true
        errorMessage = nil
        unlockErrorMessage = nil
        
        let searchText = searchText
        let filters = filters
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result: Result<PreparedTrace, Error> = Result {
                PreparedTrace(
                    trace: try TraceSessionFileLoader.decryptSession(wrapper: wrapper, password: password),
                    searchText: searchText,
                    filters: filters
                )
            }
            
            DispatchQueue.main.async {
                guard let self else { return }
                guard attemptID == self.unlockAttemptCounter else { return }
                
                self.isLoading = false
                self.isUnlocking = false
                switch result {
                case .success(let preparedTrace):
                    self.needsPassword = false
                    self.isViewingDecryptedSafeTrace = true
                    self.apply(preparedTrace)
                case .failure(let error):
                    if let loaderError = error as? TraceSessionFileLoaderError {
                        switch loaderError {
                        case .wrongPasswordOrCorruptedFile, .invalidEncryptedFile:
                            self.unlockErrorMessage = loaderError.localizedDescription
                            self.requestPasswordPrompt()
                        case .fileReadFailed, .unsupportedFormat, .passwordRequired, .newerEncryptionFormat:
                            self.errorMessage = loaderError.localizedDescription
                            self.needsPassword = false
                        }
                    } else {
                        self.errorMessage = error.localizedDescription
                        self.needsPassword = false
                    }
                }
            }
        }
    }
    
    func cancelUnlock() {
        unlockErrorMessage = nil
        needsPassword = false
        if snapshot == nil {
            errorMessage = "Encrypted trace was not unlocked."
        }
    }

    var passwordPromptMessage: String {
        let base = "Enter the password used during Safe Export to open this trace."
        guard let unlockErrorMessage else { return base }
        return "\(base)\n\n\(unlockErrorMessage)"
    }
    
    var filteredScreens: [DiagnosticSessionSnapshot.Screen] {
        filteringResult.matchingScreens
    }
    
    var availableHosts: [String] {
        filteringResult.availableHosts
    }
    
    func resetSearchAndFilters() {
        searchText = ""
        filters = TraceListFilters()
    }
    
    var requestCountTitle: String {
        let isFiltered = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || filters.hasActiveFilters
        return TraceSessionListFiltering.requestCountTitle(visibleScreens: filteredScreens, totalCount: totalRequests, isFiltered: isFiltered)
    }

    var totalRequests: Int {
        guard let snapshot else { return 0 }
        return snapshot.screens.reduce(into: 0) { $0 += $1.interactions.count }
    }
    
    func interaction(for id: String) -> NetworkInteraction? {
        interactionIndex[id]
    }
    
    private func apply(_ preparedTrace: PreparedTrace) {
        interactionIndex = preparedTrace.interactionIndex
        interactionIndexForFiltering.update(preparedTrace.interactionIndex)
        filteringResult = preparedTrace.filteringResult
        snapshot = preparedTrace.snapshot
    }
    
    private func requestPasswordPrompt() {
        needsPassword = true
        passwordPromptRequestID += 1
    }
}
