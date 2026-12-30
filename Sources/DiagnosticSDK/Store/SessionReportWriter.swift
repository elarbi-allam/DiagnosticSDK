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
    private static let entryBatchSize = ProcessInfo.processInfo.activeProcessorCount

    static func writeReport(
        of session: SessionTrace,
        format: SessionReportFormat,
        redactor: SessionTraceRedactor,
        to directory: URL = FileManager.default.temporaryDirectory
    ) throws -> URL {
        let renderer = format.renderer
        let reportURL = directory
            .appendingPathComponent(reportFileName(for: session, fileExtension: renderer.fileExtension))
        FileManager.default.createFile(atPath: reportURL.path, contents: nil)
        let fileHandle = try FileHandle(forWritingTo: reportURL)
        defer { try? fileHandle.close() }

        try write(renderer.renderDocumentStart(SessionReportSummary(session: session, redactor: redactor)), to: fileHandle)
        var entryNumber = 0
        for (screenIndex, screen) in session.screens.enumerated() {
            try write(renderer.renderScreenStart(SessionReportScreenHeader(number: screenIndex + 1, screen: screen)), to: fileHandle)
            let interactions = screen.networkInteractions
            for batchStart in stride(from: 0, to: interactions.count, by: entryBatchSize) {
                let batch = interactions[batchStart..<min(batchStart + entryBatchSize, interactions.count)]
                try autoreleasepool {
                    let renderedEntries = renderEntries(of: batch, firstNumber: entryNumber + 1, renderer: renderer, redactor: redactor)
                    for renderedEntry in renderedEntries {
                        try write(renderedEntry, to: fileHandle)
                    }
                }
                entryNumber += batch.count
            }
            try write(renderer.renderScreenEnd(), to: fileHandle)
        }
        try write(renderer.renderDocumentEnd(), to: fileHandle)
        print("✅ [DiagnosticSDK] Readable report created at: \(reportURL.path)")
        return reportURL
    }

    static func writeRequestReport(of interaction: NetworkInteraction, redactor: SessionTraceRedactor) throws -> URL {
        let renderer = PlainTextSessionReportRenderer()
        let entry = SessionReportEntry(number: 1, interaction: redactor.redacting(interaction))
        let reportURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(requestReportFileName(for: entry, fileExtension: renderer.fileExtension))
        try Data(renderer.renderEntry(entry).utf8).write(to: reportURL, options: .atomic)
        return reportURL
    }

    private static func renderEntries(
        of interactions: ArraySlice<NetworkInteraction>,
        firstNumber: Int,
        renderer: SessionReportRendering,
        redactor: SessionTraceRedactor
    ) -> [String] {
        [String](unsafeUninitializedCapacity: interactions.count) { renderedEntries, renderedCount in
            guard let firstEntry = renderedEntries.baseAddress else { return }
            DispatchQueue.concurrentPerform(iterations: interactions.count) { offset in
                autoreleasepool {
                    let interaction = redactor.redacting(interactions[interactions.startIndex + offset])
                    let renderedEntry = renderer.renderEntry(SessionReportEntry(number: firstNumber + offset, interaction: interaction))
                    (firstEntry + offset).initialize(to: renderedEntry)
                }
            }
            renderedCount = interactions.count
        }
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
