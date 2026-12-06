import Foundation

protocol SessionHistoryFileServicing: Sendable {
    func listTraceFiles() throws -> [DiagnosticTraceFileInfo]
    func deleteFile(at fileURL: URL) throws -> SessionHistoryFileService.DeletionReport
    func inspectImportedTrace(at sourceURL: URL) throws -> TraceImportCandidate
    func copyImportedJSONToDocuments(from sourceURL: URL) throws -> URL
    func createSafeExportTemporaryFile(from traceFileURL: URL, password: String) throws -> URL
    func createReadableReportTemporaryFile(from traceFileURL: URL, format: SessionReportFormat) throws -> URL
    func createShareableTraceFile(from traceFileURL: URL) throws -> URL
}

struct LiveSessionHistoryFileService: SessionHistoryFileServicing {
    func listTraceFiles() throws -> [DiagnosticTraceFileInfo] {
        try SessionHistoryFileService.listTraceFiles()
    }

    func deleteFile(at fileURL: URL) throws -> SessionHistoryFileService.DeletionReport {
        try SessionHistoryFileService.deleteFile(at: fileURL)
    }

    func inspectImportedTrace(at sourceURL: URL) throws -> TraceImportCandidate {
        try TraceImportCandidate.inspect(fileAt: sourceURL)
    }

    func copyImportedJSONToDocuments(from sourceURL: URL) throws -> URL {
        try SessionHistoryFileService.copyImportedJSONToDocuments(from: sourceURL)
    }

    func createSafeExportTemporaryFile(from traceFileURL: URL, password: String) throws -> URL {
        try SessionHistoryFileService.createSafeExportTemporaryFile(from: traceFileURL, password: password)
    }

    func createReadableReportTemporaryFile(from traceFileURL: URL, format: SessionReportFormat) throws -> URL {
        try SessionHistoryFileService.createReadableReportTemporaryFile(
            from: traceFileURL,
            format: format,
            redaction: DiagnosticConfiguration.current.exportRedaction
        )
    }

    func createShareableTraceFile(from traceFileURL: URL) throws -> URL {
        try SessionHistoryFileService.createShareableTraceFile(
            from: traceFileURL,
            redaction: DiagnosticConfiguration.current.exportRedaction
        )
    }
}
