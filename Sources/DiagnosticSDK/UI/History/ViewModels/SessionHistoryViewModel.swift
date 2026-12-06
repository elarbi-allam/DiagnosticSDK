import Foundation
import Combine

struct SessionHistoryShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

enum SessionHistorySourceFilter: Hashable {
    case all
    case thisPhone
    case imported
    
    var title: String {
        switch self {
        case .all: return "All"
        case .thisPhone: return "This Phone"
        case .imported: return "Imported"
        }
    }
}

@MainActor
final class SessionHistoryViewModel: ObservableObject {
    @Published private(set) var files: [DiagnosticTraceFileInfo] = []
    @Published private(set) var isScanning = false
    @Published var importErrorMessage: String?
    @Published var deleteErrorMessage: String?
    @Published var exportErrorMessage: String?
    @Published var shareItem: SessionHistoryShareItem?
    @Published var sourceFilter: SessionHistorySourceFilter = .all
    @Published var replayErrorMessage: String?
    @Published var isReplayPasswordPromptPresented = false
    @Published private(set) var activatingReplayFileID: String?
    @Published private(set) var pendingDeletionFile: DiagnosticTraceFileInfo?
    @Published private(set) var pendingLargeTraceImport: TraceImportCandidate?

    private var pendingReplayFile: DiagnosticTraceFileInfo?
    private var replayActivationTask: Task<Void, Never>?
    private var replayActivationGeneration: UInt64 = 0
    private var pendingDeletionTask: Task<Void, Never>?
    private var securityScopedImportSourceURL: URL?
    private let fileManager: SessionHistoryFileManaging
    private let replayCoordinator: SessionReplayCoordinating

    init(
        fileManager: SessionHistoryFileManaging,
        replayCoordinator: SessionReplayCoordinating? = nil
    ) {
        self.fileManager = fileManager
        self.replayCoordinator = replayCoordinator ?? SessionReplayCoordinator()
    }
    
    var visibleFiles: [DiagnosticTraceFileInfo] {
        let undeletedFiles = files.filter { $0.id != pendingDeletionFile?.id }
        switch sourceFilter {
        case .all:
            return undeletedFiles
        case .thisPhone:
            return undeletedFiles.filter { $0.source == .session }
        case .imported:
            return undeletedFiles.filter { $0.source == .imported }
        }
    }
    
    func refresh() {
        isScanning = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let result = Result { try self.fileManager.listTraceFiles() }
            DispatchQueue.main.async {
                self.isScanning = false
                switch result {
                case .success(let list):
                    self.files = list
                case .failure:
                    self.files = []
                }
            }
        }
    }
    
    func delete(at offsets: IndexSet) {
        let filesToDelete = offsets.compactMap { index -> DiagnosticTraceFileInfo? in
            guard visibleFiles.indices.contains(index) else { return nil }
            return visibleFiles[index]
        }
        delete(filesToDelete)
    }
    
    func delete(file: DiagnosticTraceFileInfo) {
        commitPendingDeletion()
        pendingDeletionFile = file
        pendingDeletionTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: DiagnosticUndoToast.undoWindowNanoseconds)
            guard !Task.isCancelled else { return }
            self?.commitPendingDeletion()
        }
    }
    
    func undoDeletion() {
        pendingDeletionTask?.cancel()
        pendingDeletionTask = nil
        pendingDeletionFile = nil
    }
    
    func commitPendingDeletion() {
        guard let pendingDeletionFile else { return }
        pendingDeletionTask?.cancel()
        pendingDeletionTask = nil
        self.pendingDeletionFile = nil
        delete([pendingDeletionFile])
    }
    
    func clearAllFiles() {
        commitPendingDeletion()
        let filesToDelete = files
        delete(filesToDelete)
    }
    
    func importExternalTrace(from sourceURL: URL) {
        stopAccessingImportSource()
        if sourceURL.startAccessingSecurityScopedResource() {
            securityScopedImportSourceURL = sourceURL
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let result = Result { try self.fileManager.inspectImportedTrace(at: sourceURL) }
            DispatchQueue.main.async {
                switch result {
                case .success(let candidate) where candidate.requiresSizeConfirmation:
                    self.pendingLargeTraceImport = candidate
                case .success(let candidate):
                    self.copyImportedTrace(of: candidate)
                case .failure(let error):
                    self.stopAccessingImportSource()
                    self.importErrorMessage = error.localizedDescription
                }
            }
        }
    }

    func confirmLargeTraceImport() {
        guard let pendingLargeTraceImport else { return }
        self.pendingLargeTraceImport = nil
        copyImportedTrace(of: pendingLargeTraceImport)
    }

    func cancelLargeTraceImport() {
        guard pendingLargeTraceImport != nil else { return }
        pendingLargeTraceImport = nil
        stopAccessingImportSource()
    }

    private func copyImportedTrace(of candidate: TraceImportCandidate) {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let result = Result { try self.fileManager.copyImportedTrace(from: candidate.sourceURL) }
            DispatchQueue.main.async {
                self.stopAccessingImportSource()
                switch result {
                case .success(let importedURL):
                    print("✅ [DiagnosticSDK] Imported trace JSON: \(importedURL.lastPathComponent)")
                    self.importErrorMessage = nil
                    self.refresh()
                case .failure(let error):
                    self.importErrorMessage = error.localizedDescription
                }
            }
        }
    }
    
    private func stopAccessingImportSource() {
        securityScopedImportSourceURL?.stopAccessingSecurityScopedResource()
        securityScopedImportSourceURL = nil
    }

    func selectFilter(_ filter: SessionHistorySourceFilter) {
        sourceFilter = filter
    }

    func isActivatingReplay(of file: DiagnosticTraceFileInfo) -> Bool {
        activatingReplayFileID == file.id
    }

    func activateReplay(
        for file: DiagnosticTraceFileInfo,
        password: String? = nil
    ) {
        replayActivationTask?.cancel()

        replayActivationGeneration += 1
        let generation = replayActivationGeneration

        replayErrorMessage = nil
        activatingReplayFileID = file.id

        replayActivationTask = Task { [weak self] in
            guard let self else { return }

            defer {
                if generation == self.replayActivationGeneration {
                    self.activatingReplayFileID = nil
                }
            }

            guard !Task.isCancelled else { return }

            do {
                try Task.checkCancellation()
                try await self.replayCoordinator.activateReplay(
                    for: file,
                    password: password
                )
                self.replayErrorMessage = nil
            } catch {
                guard !(error is CancellationError) else { return }
                if let loaderError = error as? TraceSessionFileLoaderError,
                   case .passwordRequired = loaderError {
                    self.pendingReplayFile = file
                    self.replayErrorMessage = nil
                    self.isReplayPasswordPromptPresented = true
                    return
                }
                self.replayErrorMessage = error.localizedDescription
            }
        }
    }

    func resumeReplayActivation(with password: String) {
        guard let file = pendingReplayFile else { return }
        let normalized = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return }
        clearPendingReplay()
        activateReplay(for: file, password: normalized)
    }

    func cancelReplayPasswordPrompt() {
        isReplayPasswordPromptPresented = false
        clearPendingReplay()
    }

    private func clearPendingReplay() {
        pendingReplayFile = nil
    }

    func stopReplay() {
        replayCoordinator.stopReplay()
    }

    func isReplaySelected(_ file: DiagnosticTraceFileInfo) -> Bool {
        replayCoordinator.isReplaySelected(file)
    }

    func prepareShare(for file: DiagnosticTraceFileInfo) {
        exportErrorMessage = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let result = Result { try self.fileManager.createShareableTraceFile(from: file.url) }

            DispatchQueue.main.async {
                switch result {
                case .success(let shareableURL):
                    self.shareItem = SessionHistoryShareItem(url: shareableURL)
                case .failure(let error):
                    self.exportErrorMessage = error.localizedDescription
                }
            }
        }
    }
    
    func prepareReadableReportShare(for file: DiagnosticTraceFileInfo, format: SessionReportFormat) {
        exportErrorMessage = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let result = Result { try self.fileManager.createReadableReportTemporaryFile(from: file.url, format: format) }
            
            DispatchQueue.main.async {
                switch result {
                case .success(let reportURL):
                    self.shareItem = SessionHistoryShareItem(url: reportURL)
                case .failure(let error):
                    self.exportErrorMessage = error.localizedDescription
                }
            }
        }
    }
    
    func prepareSafeShare(for file: DiagnosticTraceFileInfo, password: String) {
        exportErrorMessage = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let result = Result { try self.fileManager.createSafeExportTemporaryFile(from: file.url, password: password) }
            
            DispatchQueue.main.async {
                switch result {
                case .success(let safeURL):
                    self.exportErrorMessage = nil
                    self.shareItem = SessionHistoryShareItem(url: safeURL)
                case .failure(let error):
                    self.exportErrorMessage = error.localizedDescription
                }
            }
        }
    }

    private func delete(_ filesToDelete: [DiagnosticTraceFileInfo]) {
        guard !filesToDelete.isEmpty else { return }
        replayCoordinator.releaseReplay(of: filesToDelete)

        let idsToDelete = Set(filesToDelete.map(\.id))
        files.removeAll { idsToDelete.contains($0.id) }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let firstErrorMessage = self.executeDelete(filesToDelete)
            DispatchQueue.main.async {
                self.deleteErrorMessage = firstErrorMessage
                self.refresh()
            }
        }
    }

    private func executeDelete(_ filesToDelete: [DiagnosticTraceFileInfo]) -> String? {
        var firstErrorMessage: String?

        for file in filesToDelete {
            do {
                print("[DiagnosticSDK] Delete requested for: \(file.fileName) at \(file.url.path)")
                let report = try fileManager.deleteTraceFile(at: file.url)
                if report.deleted {
                    print("✅ [DiagnosticSDK] Deleted trace JSON: \(file.fileName)")
                    print("[DiagnosticSDK] \(report.debugMessage)")
                } else if firstErrorMessage == nil {
                    print("[DiagnosticSDK] Delete skipped (file not found): \(file.fileName)")
                    print("[DiagnosticSDK] \(report.debugMessage)")
                    firstErrorMessage = "File not found on disk: \(file.fileName)"
                }
            } catch {
                print("❌ [DiagnosticSDK] Failed to delete trace JSON \(file.fileName): \(error.localizedDescription)")
                if firstErrorMessage == nil {
                    firstErrorMessage = error.localizedDescription
                }
            }
        }

        return firstErrorMessage
    }
}
