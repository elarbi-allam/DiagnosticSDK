import Foundation

protocol SessionHistoryFileManaging {
    func listTraceFiles() throws -> [DiagnosticTraceFileInfo]
    func deleteTraceFile(at fileURL: URL) throws -> SessionHistoryFileService.DeletionReport
    func inspectImportedTrace(at sourceURL: URL) throws -> TraceImportCandidate
    func copyImportedTrace(from sourceURL: URL) throws -> URL
    func createSafeExportTemporaryFile(from traceFileURL: URL, password: String) throws -> URL
    func createReadableReportTemporaryFile(from traceFileURL: URL, format: SessionReportFormat) throws -> URL
    func createShareableTraceFile(from traceFileURL: URL) throws -> URL
}

struct SessionHistoryFileManager: SessionHistoryFileManaging {
    private let fileService: SessionHistoryFileServicing

    init(fileService: SessionHistoryFileServicing) {
        self.fileService = fileService
    }

    func listTraceFiles() throws -> [DiagnosticTraceFileInfo] {
        try fileService.listTraceFiles()
    }

    func deleteTraceFile(at fileURL: URL) throws -> SessionHistoryFileService.DeletionReport {
        try fileService.deleteFile(at: fileURL)
    }

    func inspectImportedTrace(at sourceURL: URL) throws -> TraceImportCandidate {
        try fileService.inspectImportedTrace(at: sourceURL)
    }

    func copyImportedTrace(from sourceURL: URL) throws -> URL {
        try fileService.copyImportedJSONToDocuments(from: sourceURL)
    }

    func createSafeExportTemporaryFile(from traceFileURL: URL, password: String) throws -> URL {
        try fileService.createSafeExportTemporaryFile(from: traceFileURL, password: password)
    }

    func createReadableReportTemporaryFile(from traceFileURL: URL, format: SessionReportFormat) throws -> URL {
        try fileService.createReadableReportTemporaryFile(from: traceFileURL, format: format)
    }

    func createShareableTraceFile(from traceFileURL: URL) throws -> URL {
        try fileService.createShareableTraceFile(from: traceFileURL)
    }
}
