import Foundation

enum SessionReportFormat {
    case plainText
    case html

    var renderer: SessionReportRendering {
        switch self {
        case .plainText: return PlainTextSessionReportRenderer()
        case .html: return HTMLSessionReportRenderer()
        }
    }
}

enum SessionReportWriter {

    static func writeReport(of session: SessionTrace, format: SessionReportFormat, redaction: DiagnosticExportRedaction) throws -> URL {
        let renderer = format.renderer
        let redactor = SessionTraceRedactor(redaction: redaction)
        let reportURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(reportFileName(for: session, fileExtension: renderer.fileExtension))
        FileManager.default.createFile(atPath: reportURL.path, contents: nil)
        let fileHandle = try FileHandle(forWritingTo: reportURL)
        defer { try? fileHandle.close() }

        try write(renderer.renderDocumentStart(SessionReportSummary(session: session)), to: fileHandle)
        var entryNumber = 0
        for (screenIndex, screen) in session.screens.enumerated() {
            try write(renderer.renderScreenStart(SessionReportScreenHeader(number: screenIndex + 1, screen: screen)), to: fileHandle)
            for interaction in screen.networkInteractions {
                entryNumber += 1
                try autoreleasepool {
                    try write(renderer.renderEntry(SessionReportEntry(number: entryNumber, interaction: redactor.redacting(interaction))), to: fileHandle)
                }
            }
            try write(renderer.renderScreenEnd(), to: fileHandle)
        }
        try write(renderer.renderDocumentEnd(), to: fileHandle)
        print("✅ [DiagnosticSDK] Readable report created at: \(reportURL.path)")
        return reportURL
    }

    static func writeRequestReport(of interaction: NetworkInteraction, redaction: DiagnosticExportRedaction) throws -> URL {
        let renderer = PlainTextSessionReportRenderer()
        let entry = SessionReportEntry(number: 1, interaction: SessionTraceRedactor(redaction: redaction).redacting(interaction))
        let reportURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(requestReportFileName(for: entry, fileExtension: renderer.fileExtension))
        try Data(renderer.renderEntry(entry).utf8).write(to: reportURL, options: .atomic)
        return reportURL
    }

    private static func write(_ text: String, to fileHandle: FileHandle) throws {
        try fileHandle.write(contentsOf: Data(text.utf8))
    }

    private static func reportFileName(for session: SessionTrace, fileExtension: String) -> String {
        let shortIdentifier = session.sessionId.filter(\.isHexDigit).prefix(7).uppercased()
        return "Dx_\(shortIdentifier.isEmpty ? "0000000" : shortIdentifier)_Report.\(fileExtension)"
    }

    private static func requestReportFileName(for entry: SessionReportEntry, fileExtension: String) -> String {
        let readableHost = entry.host.filter { $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }
        return "Request_\(entry.method)_\(readableHost.isEmpty ? "unknown-host" : readableHost).\(fileExtension)"
    }
}
