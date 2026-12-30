import Foundation

/// A high-performance, thread-safe store that manages the diagnostic session in memory.
public final class DiagnosticSessionStore: NetworkStoreProtocol, @unchecked Sendable {
    
    /// The shared singleton instance accessed by the interception engine.
    public static let shared = DiagnosticSessionStore()
    
    // MARK: - State
    
    /// The current hierarchical session trace held entirely in RAM.
    private var currentSession: SessionTrace
    let currentSessionID: String
    
    /// A concurrent dispatch queue acting as a read-write lock to prevent race conditions.
    private let isolationQueue = DispatchQueue(label: "com.diagnosticsdk.sessionstore.isolation", attributes: .concurrent)
    private let exportQueue = DispatchQueue(label: "com.diagnosticsdk.sessionstore.export", qos: .userInitiated)
    
    /// Maps a screen visit id to the corresponding screen node index.
    private var screenIndexByVisitId: [Int: Int] = [:]
    private var replayedRecordingIDsByInteractionID: [String: String] = [:]
    private var interactionLocationsById: [String: InteractionLocation] = [:]
    private var isUpdateNotificationScheduled = false
    private let configuredRetainedBodyByteBudget: Int?
    private var retainedBodyByteCount = 0
    private var interactionIdsInEvictionOrder: [String] = []
    private var nextEvictionIndex = 0
    private var evictionPassedInteractionIds: Set<String> = []
    private var discardedBodyCount = 0
    private var interactionIdsInInsertionOrder: [String] = []
    private let configuredMaximumInteractionCount: Int?
    private let archiveWriter: SessionArchiveWriter
    
    private static let updateNotificationCoalescingInterval: TimeInterval = 0.15
    
    private struct InteractionLocation {
        let screenIndex: Int
        let interactionIndex: Int
    }
    
    // MARK: - Initialization
    
    init(
        retainedBodyByteBudget: Int? = nil,
        maximumInteractionCount: Int? = nil,
        archiveWriter: SessionArchiveWriter = SessionArchiveWriter()
    ) {
        self.archiveWriter = archiveWriter
        let session = SessionTrace()
        self.currentSession = session
        self.currentSessionID = session.sessionId
        self.configuredRetainedBodyByteBudget = retainedBodyByteBudget
        self.configuredMaximumInteractionCount = maximumInteractionCount
    }

    private var retainedBodyByteBudget: Int {
        configuredRetainedBodyByteBudget ?? DiagnosticConfiguration.current.captureLimits.sessionBodyByteBudget
    }
    
    private var currentMetadata: TraceMetadata {
        var metadata = currentSession.metadata
        metadata.environmentName = DiagnosticConfiguration.current.environmentName
        return metadata
    }

    // MARK: - NetworkStoreProtocol Implementation
    
    /// Asynchronously stores a captured network event into the hierarchical tree.
    /// - Parameter event: The raw network event intercepted from URLSession.
    public func save(event: NetworkEvent) {
        isolationQueue.async(flags: .barrier) { [weak self] in
            guard let self else { return }
            self.storeCompletedInteraction(from: event)
            self.scheduleUpdateNotification()
        }
    }
    
    /// Clears captured screens and interactions while preserving the active session identity.
    public func clearCurrentSessionContent() {
        isolationQueue.async(flags: .barrier) { [weak self] in
            guard let self else { return }
            self.currentSession.screens.removeAll(keepingCapacity: false)
            self.screenIndexByVisitId.removeAll(keepingCapacity: false)
            self.replayedRecordingIDsByInteractionID.removeAll(keepingCapacity: false)
            self.interactionLocationsById.removeAll(keepingCapacity: false)
            self.interactionIdsInEvictionOrder.removeAll(keepingCapacity: false)
            self.nextEvictionIndex = 0
            self.evictionPassedInteractionIds.removeAll(keepingCapacity: false)
            self.interactionIdsInInsertionOrder.removeAll(keepingCapacity: false)
            self.discardedBodyCount = 0
            self.retainedBodyByteCount = 0
            self.scheduleUpdateNotification()
        }
    }
    
    func clearCurrentSessionContent(startedBefore cutoffDate: Date) {
        isolationQueue.async(flags: .barrier) { [weak self] in
            guard let self else { return }
            self.removeInteractions { $0.startedAt < cutoffDate }
            self.scheduleUpdateNotification()
        }
    }

    private func removeInteractions(where shouldRemove: (NetworkInteraction) -> Bool) {
        var keptScreenIndexByFormerIndex: [Int: Int] = [:]
        var keptScreens: [ScreenNode] = []
        for (formerScreenIndex, screen) in currentSession.screens.enumerated() {
            screen.networkInteractions.removeAll(where: shouldRemove)
            guard !screen.networkInteractions.isEmpty else { continue }
            keptScreenIndexByFormerIndex[formerScreenIndex] = keptScreens.count
            keptScreens.append(screen)
        }
        currentSession.screens = keptScreens
        screenIndexByVisitId = screenIndexByVisitId.compactMapValues { keptScreenIndexByFormerIndex[$0] }

        interactionLocationsById.removeAll(keepingCapacity: true)
        for (screenIndex, screen) in keptScreens.enumerated() {
            for (interactionIndex, interaction) in screen.networkInteractions.enumerated() {
                interactionLocationsById[interaction.id] = InteractionLocation(screenIndex: screenIndex, interactionIndex: interactionIndex)
            }
        }
        replayedRecordingIDsByInteractionID = replayedRecordingIDsByInteractionID.filter { interactionLocationsById[$0.key] != nil }
        interactionIdsInEvictionOrder = interactionIdsInEvictionOrder[nextEvictionIndex...]
            .filter { interactionLocationsById[$0] != nil }
        nextEvictionIndex = 0
        evictionPassedInteractionIds = evictionPassedInteractionIds.filter { interactionLocationsById[$0] != nil }
        interactionIdsInInsertionOrder = interactionIdsInInsertionOrder.filter { interactionLocationsById[$0] != nil }
        let keptInteractions = keptScreens.flatMap(\.networkInteractions)
        discardedBodyCount = keptInteractions.filter(\.hasBodyDiscardedForMemoryBudget).count
        retainedBodyByteCount = keptInteractions.reduce(0) { $0 + $1.retainedBodyByteCount }
    }

    private func removeOldestInteractionsAboveTheLimit() {
        let maximumInteractionCount = configuredMaximumInteractionCount ?? DiagnosticConfiguration.current.captureLimits.maximumLiveInteractionCount
        let removalBatchSize = max(maximumInteractionCount / 10, 1)
        guard interactionIdsInInsertionOrder.count > maximumInteractionCount + removalBatchSize else { return }
        let removedInteractionIds = Set(interactionIdsInInsertionOrder.prefix(interactionIdsInInsertionOrder.count - maximumInteractionCount))
        removeInteractions { removedInteractionIds.contains($0.id) }
    }

    func beginInteraction(_ interactionStart: NetworkInteractionStart) {
        isolationQueue.async(flags: .barrier) { [weak self] in
            guard let self, self.interactionLocationsById[interactionStart.id] == nil else { return }
            let pendingInteraction = NetworkInteraction(
                id: interactionStart.id,
                request: self.makeRequestDetails(from: interactionStart.requestModel),
                screenName: interactionStart.screenName,
                startedAt: interactionStart.startedAt
            )
            self.appendInteraction(
                pendingInteraction,
                screenName: interactionStart.screenName,
                visitId: interactionStart.screenVisitId
            )
            self.scheduleUpdateNotification()
        }
    }
    
    func updateTiming(_ timing: NetworkTiming, forInteractionId interactionId: String) {
        isolationQueue.async(flags: .barrier) { [weak self] in
            guard let self, let location = self.interactionLocationsById[interactionId] else { return }
            let screen = self.currentSession.screens[location.screenIndex]
            screen.networkInteractions[location.interactionIndex].timing = timing
            screen.networkInteractions[location.interactionIndex].durationMs = timing.preferredDurationMs
            self.scheduleUpdateNotification()
        }
    }
    
    func interruptPendingInteractions() {
        isolationQueue.async(flags: .barrier) { [weak self] in
            guard let self else { return }
            var hasInterruptedInteraction = false
            for screen in self.currentSession.screens {
                for interactionIndex in screen.networkInteractions.indices where screen.networkInteractions[interactionIndex].response == nil {
                    screen.networkInteractions[interactionIndex].response = .interruptedCapture()
                    hasInterruptedInteraction = true
                }
            }
            if hasInterruptedInteraction {
                self.scheduleUpdateNotification()
            }
        }
    }
    
    private func scheduleUpdateNotification() {
        guard !isUpdateNotificationScheduled, DiagnosticRuntimeState.isDashboardVisible.value else { return }
        isUpdateNotificationScheduled = true
        isolationQueue.asyncAfter(deadline: .now() + Self.updateNotificationCoalescingInterval, flags: .barrier) { [weak self] in
            guard let self else { return }
            self.isUpdateNotificationScheduled = false
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .diagnosticSessionStoreDidUpdate, object: self)
            }
        }
    }
    
    // MARK: - Tree Building Logic
    
    private func storeCompletedInteraction(from event: NetworkEvent) {
        let completedInteraction = mapToInteraction(event)
        if let replayedRecordingID = event.replayedRecordingID {
            replayedRecordingIDsByInteractionID[completedInteraction.id] = replayedRecordingID
        }
        if let location = interactionLocationsById[completedInteraction.id] {
            let screen = currentSession.screens[location.screenIndex]
            let replacedInteraction = screen.networkInteractions[location.interactionIndex]
            screen.networkInteractions[location.interactionIndex] = completedInteraction
            retainedBodyByteCount += completedInteraction.retainedBodyByteCount - replacedInteraction.retainedBodyByteCount
            if evictionPassedInteractionIds.remove(completedInteraction.id) != nil {
                interactionIdsInEvictionOrder.append(completedInteraction.id)
            }
            discardOldestBodiesUntilWithinBudget()
            return
        }
        appendInteraction(completedInteraction, screenName: event.request.screenName, visitId: event.request.screenVisitId)
    }
    
    private func appendInteraction(_ interaction: NetworkInteraction, screenName: String?, visitId: Int?) {
        let screenIndex = screenIndexForAppending(screenName: screenName ?? "Background", visitId: visitId)
        let screen = currentSession.screens[screenIndex]
        screen.networkInteractions.append(interaction)
        interactionLocationsById[interaction.id] = InteractionLocation(
            screenIndex: screenIndex,
            interactionIndex: screen.networkInteractions.count - 1
        )
        interactionIdsInEvictionOrder.append(interaction.id)
        interactionIdsInInsertionOrder.append(interaction.id)
        retainedBodyByteCount += interaction.retainedBodyByteCount
        discardOldestBodiesUntilWithinBudget()
        removeOldestInteractionsAboveTheLimit()
    }
    
    private func discardOldestBodiesUntilWithinBudget() {
        while retainedBodyByteCount > retainedBodyByteBudget, nextEvictionIndex < interactionIdsInEvictionOrder.count {
            let interactionId = interactionIdsInEvictionOrder[nextEvictionIndex]
            nextEvictionIndex += 1
            guard let location = interactionLocationsById[interactionId] else { continue }
            evictionPassedInteractionIds.insert(interactionId)
            let screen = currentSession.screens[location.screenIndex]
            let interaction = screen.networkInteractions[location.interactionIndex]
            guard interaction.retainedBodyByteCount > 0 else { continue }
            retainedBodyByteCount -= interaction.retainedBodyByteCount
            discardedBodyCount += 1
            screen.networkInteractions[location.interactionIndex] = interaction.discardingStoredBodies()
        }
    }
    
    private func screenIndexForAppending(screenName: String, visitId: Int?) -> Int {
        if let visitId {
            if let screenIndex = screenIndexByVisitId[visitId], screenIndex < currentSession.screens.count {
                return screenIndex
            }
            let screenIndex = appendScreen(named: screenName)
            screenIndexByVisitId[visitId] = screenIndex
            return screenIndex
        }
        if let lastScreenIndex = currentSession.screens.indices.last,
           currentSession.screens[lastScreenIndex].name == screenName {
            return lastScreenIndex
        }
        return appendScreen(named: screenName)
    }
    
    private func appendScreen(named screenName: String) -> Int {
        currentSession.screens.append(ScreenNode(name: screenName))
        return currentSession.screens.count - 1
    }
    
    // MARK: - Data Mapping
    
    /// Maps a flat NetworkEvent into the hierarchical NetworkInteraction format.
    private func mapToInteraction(_ event: NetworkEvent) -> NetworkInteraction {
        var interaction = NetworkInteraction(
            id: event.captureId ?? UUID().uuidString,
            request: makeRequestDetails(from: event.request),
            screenName: event.request.screenName,
            startedAt: event.startedAt ?? event.timestamp
        )
        interaction.timing = event.timing
        
        if let response = event.response {
            interaction.response = ResponseDetails(
                status: response.statusCode,
                headers: response.headers,
                bodyBase64: response.bodyBase64,
                bodySizeBytes: response.bodySizeBytes,
                errorDescription: response.errorDescription,
                bodyEncoding: response.bodyEncoding,
                bodyCaptureLimitBytes: response.bodyCaptureLimitBytes,
                bodyOmission: response.bodyOmission,
                networkError: response.networkError,
                finalURL: response.finalURL
            )
            
            interaction.durationMs = event.durationMs
        }
        
        return interaction
    }
    
    private func makeRequestDetails(from request: RequestModel) -> RequestDetails {
        RequestDetails(
            url: request.url,
            method: request.method,
            headers: request.headers,
            bodyBase64: request.body,
            bodySizeBytes: request.bodySizeBytes ?? request.body?.utf8.count ?? 0,
            bodyEncoding: request.bodyEncoding,
            bodyCaptureLimitBytes: request.bodyCaptureLimitBytes,
            bodyOmission: request.bodyOmission,
            bodyFingerprint: request.bodyFingerprint
        )
    }
}

// MARK: - Notifications

public extension Notification.Name {
    static let diagnosticSessionStoreDidUpdate = Notification.Name("com.diagnosticsdk.sessionstore.didUpdate")
}

// MARK: - File System Export

extension DiagnosticSessionStore {

    @discardableResult
    public func exportSessionToDisk() async -> URL? {
        await DiagnosticExportProgressCoordinator.shared.showingProgress {
            await withCheckedContinuation { continuation in
                saveSessionToHistory { continuation.resume(returning: $0) }
            }
        }
    }

    func exportSessionForSharing(completion: @escaping (URL?) -> Void) {
        shareCurrentSession(completion: completion) { store, session in
            store.writeShareableSession(session)
        }
    }

    func saveSessionToHistory(completion: @escaping (URL?) -> Void) {
        exportCurrentSession(completion: completion) { store, session in
            store.writeSessionToDocuments(session)
        }
    }
    
    @discardableResult
    public func exportSessionSafelyToTemporary(password: String) async -> URL? {
        await DiagnosticExportProgressCoordinator.shared.showingProgress {
            await withCheckedContinuation { continuation in
                exportSessionSafely(password: password) { continuation.resume(returning: $0) }
            }
        }
    }

    func exportSessionReport(format: SessionReportFormat, completion: @escaping (URL?) -> Void) {
        shareCurrentSession(completion: completion) { _, session in
            try? SessionReportWriter.writeReport(of: session, format: format, redactor: .sharing)
        }
    }

    func exportSessionSafely(password: String, completion: @escaping (URL?) -> Void) {
        shareCurrentSession(completion: completion) { store, session in
            store.writeEncryptedSessionToTemporaryDirectory(session, password: password)
        }
    }

    func exportSessionArchive(
        _ content: SessionArchiveContent,
        reportingTo progress: Progress,
        completion: @escaping (URL?) -> Void
    ) {
        exportCurrentSession(completion: completion) { store, session in
            guard let archiveURL = store.writeArchive(of: session, containing: content, reportingTo: progress) else { return nil }
            if !content.documents.isEmpty {
                _ = store.writeSessionToDocuments(session)
            }
            return archiveURL
        }
    }

    private func shareCurrentSession(
        completion: @escaping (URL?) -> Void,
        writing write: @escaping (DiagnosticSessionStore, SessionTrace) -> URL?
    ) {
        exportCurrentSession(completion: completion) { store, session in
            _ = store.writeSessionToDocuments(session)
            return write(store, session)
        }
    }

    private func exportCurrentSession(
        completion: @escaping (URL?) -> Void,
        writing write: @escaping (DiagnosticSessionStore, SessionTrace) -> URL?
    ) {
        isolationQueue.async { [weak self] in
            guard let self else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            let session = makeCurrentSessionCopy()
            exportQueue.async {
                let exportedURL = write(self, session)
                DispatchQueue.main.async {
                    completion(exportedURL)
                }
            }
        }
    }

    private func makeCurrentSessionCopy() -> SessionTrace {
        var sessionCopy = currentSession
        sessionCopy.metadata = currentMetadata
        sessionCopy.screens = currentSession.screens.map { screen in
            ScreenNode(copying: screen, networkInteractions: screen.networkInteractions)
        }
        return sessionCopy
    }

    private func writeEncryptedSessionToTemporaryDirectory(_ session: SessionTrace, password: String) -> URL? {
        do {
            let tempURL = try writeEncryptedSession(
                SessionTraceRedactor.sharing.redacting(session),
                password: password,
                to: FileManager.default.temporaryDirectory
            )
            print("✅ [DiagnosticSDK] Safe export created in temporary directory: \(tempURL.path)")
            return tempURL
        } catch {
            print("❌ [DiagnosticSDK] Safe export failed: \(error.localizedDescription)")
            return nil
        }
    }
    
    private func writeEncryptedSession(_ session: SessionTrace, password: String, to directory: URL) throws -> URL {
        let jsonData = try SessionTraceJSONCodec.encode(session)
        let wrapped = try TraceEncryptionService.encryptTraceJSON(jsonData, password: password)
        let encryptedURL = directory.appendingPathComponent(safeExportFileName(for: session))
        try JSONEncoder().encode(wrapped).write(to: encryptedURL, options: .atomic)
        return encryptedURL
    }

    private func writeArchive(
        of session: SessionTrace,
        containing content: SessionArchiveContent,
        reportingTo progress: Progress
    ) -> URL? {
        let archiveName = (exportFileName(for: session) as NSString).deletingPathExtension
        do {
            return try archiveWriter.writeArchive(
                named: archiveName,
                screenshots: content.screenshots,
                reportingTo: progress
            ) { directory in
                guard !content.documents.isEmpty else { return }
                let redactedSession = SessionTraceRedactor.sharing.redacting(session)
                try progress.completeStep()
                for document in content.documents {
                    try autoreleasepool {
                        try write(document, ofRedacted: redactedSession, to: directory)
                    }
                    try progress.completeStep()
                }
            }
        } catch is CancellationError {
            print("ℹ️ [DiagnosticSDK] ZIP export cancelled")
            return nil
        } catch {
            print("❌ [DiagnosticSDK] ZIP export failed: \(error.localizedDescription)")
            return nil
        }
    }

    private func write(_ document: SessionArchiveDocument, ofRedacted session: SessionTrace, to directory: URL) throws {
        switch document {
        case .sessionFile:
            try SessionTraceJSONCodec.encode(session)
                .write(to: directory.appendingPathComponent(exportFileName(for: session)), options: .atomic)
        case .htmlReport:
            _ = try SessionReportWriter.writeReport(of: session, format: .html, redactor: .disabled, to: directory)
        case .textReport:
            _ = try SessionReportWriter.writeReport(of: session, format: .plainText, redactor: .disabled, to: directory)
        case .encryptedSession(let password):
            _ = try writeEncryptedSession(session, password: password, to: directory)
        }
    }

    private func writeShareableSession(_ session: SessionTrace) -> URL? {
        guard let savedURL = write(session, to: FileManager.default.temporaryDirectory) else { return nil }
        do {
            return try RedactedTraceFileWriter.shareableFile(
                for: session,
                savedAt: savedURL,
                redactor: .sharing
            )
        } catch {
            print("❌ [DiagnosticSDK] Shareable export failed: \(error.localizedDescription)")
            return nil
        }
    }

    private func writeSessionToDocuments(_ session: SessionTrace) -> URL? {
        guard let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            print("❌ [DiagnosticSDK] Failed to export session to disk: missing Documents directory")
            return nil
        }
        return write(session, to: documentsPath)
    }

    private func write(_ session: SessionTrace, to directory: URL) -> URL? {
        do {
            let jsonData = try SessionTraceJSONCodec.encode(session)
            let filePath = directory.appendingPathComponent(exportFileName(for: session))
            try jsonData.write(to: filePath, options: .atomic)
            print("✅ [DiagnosticSDK] Session exported successfully to: \(filePath.path)")
            return filePath
        } catch let error as SessionTraceJSONCodecError {
            print("❌ [DiagnosticSDK] Failed to export session to disk: \(error.localizedDescription)")
        } catch {
            print("❌ [DiagnosticSDK] Failed to export session to disk: \(error.localizedDescription)")
        }
        return nil
    }
    
    /// Builds a deterministic export file name so one session always overwrites the same JSON file.
    private func exportFileName(for session: SessionTrace) -> String {
        let rawId = session.sessionId.isEmpty
            ? ISO8601DateFormatter().string(from: session.startedAt)
            : session.sessionId
        let normalized = rawId
            .uppercased()
            .filter(\.isHexDigit)
        let shortIdentifier = String(normalized.prefix(7))
        return "Dx_\(shortIdentifier.isEmpty ? "0000000" : shortIdentifier).json"
    }
    
    /// Builds a deterministic temporary file name for encrypted exports.
    private func safeExportFileName(for session: SessionTrace) -> String {
        let regularName = exportFileName(for: session)
        let baseName = regularName.replacingOccurrences(of: ".json", with: "")
        return "\(baseName)_S.json"
    }
}

// MARK: - UI Snapshot (Read-Only)

/// A read-only, value-type snapshot tailored for SwiftUI rendering.
/// This avoids exposing mutable arrays from `ScreenNode` (a reference type) to the UI layer.
public struct DiagnosticSessionSnapshot: Sendable, Equatable {
    public struct Metadata: Sendable, Equatable {
        public let appName: String
        public let appVersion: String
        public let appBuild: String
        public let bundleIdentifier: String
        public let osVersion: String
        public let deviceModel: String
        public let deviceName: String
        public let language: String
        public let timeZone: String
        public let buildConfiguration: String
        public let environmentName: String
        public let sdkVersion: String
    }
    
    public struct Screen: Identifiable, Sendable, Equatable {
        public let id: String
        public let name: String
        public let enteredAt: Date
        public let exitedAt: Date?
        public let interactions: [Interaction]
    }
    
    public struct Interaction: Identifiable, Sendable, Equatable {
        public let id: String
        public let startedAt: Date
        public let durationMs: Int?
        public let method: String
        public let url: String
        public let status: Int?
        public let responseBodySizeBytes: Int?
        public let isMocked: Bool
        public let responseAvailability: ResponseAvailability

        public var isPending: Bool {
            responseAvailability == .awaiting
        }
    }
    
    public let sessionId: String
    public let startedAt: Date
    public let metadata: Metadata
    public let screens: [Screen]
    public let discardedBodyCount: Int
    
    public init(sessionId: String, startedAt: Date, metadata: Metadata, screens: [Screen], discardedBodyCount: Int = 0) {
        self.sessionId = sessionId
        self.startedAt = startedAt
        self.metadata = metadata
        self.screens = screens
        self.discardedBodyCount = discardedBodyCount
    }
}

extension DiagnosticSessionStore {
    
    /// Thread-safe lookup for a full interaction payload by id.
    /// This is used by detail screens where lightweight snapshots are insufficient.
    public func getInteraction(byId id: String) -> NetworkInteraction? {
        isolationQueue.sync {
            guard let location = interactionLocationsById[id] else { return nil }
            return currentSession.screens[location.screenIndex].networkInteractions[location.interactionIndex]
        }
    }
    
    func makeCompletedLiveRequests() -> [ReplayLiveRequest] {
        isolationQueue.sync {
            currentSession.screens
                .flatMap(\.networkInteractions)
                .filter { $0.response != nil }
                .map { ReplayLiveRequest(interaction: $0, replayedRecordingID: replayedRecordingIDsByInteractionID[$0.id]) }
        }
    }

    /// Produces a thread-safe snapshot for UI rendering.
    /// - Important: This executes a synchronous read on the store's isolation queue.
    public func makeSnapshot() -> DiagnosticSessionSnapshot {
        isolationQueue.sync {
            let screens: [DiagnosticSessionSnapshot.Screen] = currentSession.screens.map { screen in
                let interactions = screen.networkInteractions.map { interaction in
                    DiagnosticSessionSnapshot.Interaction(
                        interaction: interaction,
                        isMocked: replayedRecordingIDsByInteractionID[interaction.id] != nil,
                        captureSource: .liveSession
                    )
                }
                
                return DiagnosticSessionSnapshot.Screen(
                    id: screen.id,
                    name: screen.name,
                    enteredAt: screen.enteredAt,
                    exitedAt: screen.exitedAt,
                    interactions: interactions
                )
            }
            
            return DiagnosticSessionSnapshot(
                sessionId: currentSession.sessionId,
                startedAt: currentSession.startedAt,
                metadata: DiagnosticSessionSnapshot.Metadata(traceMetadata: currentMetadata),
                screens: screens,
                discardedBodyCount: discardedBodyCount
            )
        }
    }
}

private extension NetworkInteraction {
    var retainedBodyByteCount: Int {
        (request.bodyBase64?.utf8.count ?? 0) + (response?.bodyBase64?.utf8.count ?? 0)
    }

    var hasBodyDiscardedForMemoryBudget: Bool {
        request.bodyOmission == .memoryBudget || response?.bodyOmission == .memoryBudget
    }

    func discardingStoredBodies() -> NetworkInteraction {
        replacing(request: request.discardingStoredBody(), response: response?.discardingStoredBody())
    }
}

private extension RequestDetails {
    func discardingStoredBody() -> RequestDetails {
        guard bodyBase64 != nil else { return self }
        return RequestDetails(
            url: url,
            method: method,
            headers: headers,
            bodyBase64: nil,
            bodySizeBytes: bodySizeBytes,
            bodyOmission: .memoryBudget,
            bodyFingerprint: knownBodyFingerprint
        )
    }
}

private extension ResponseDetails {
    func discardingStoredBody() -> ResponseDetails {
        guard bodyBase64 != nil else { return self }
        return ResponseDetails(
            status: status,
            headers: headers,
            bodyBase64: nil,
            bodySizeBytes: bodySizeBytes,
            errorDescription: errorDescription,
            bodyOmission: .memoryBudget,
            networkError: networkError,
            finalURL: finalURL
        )
    }
}
