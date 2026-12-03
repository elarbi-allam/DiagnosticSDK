import Foundation

enum RedactedTraceFileWriter {
    static func shareableFile(for session: SessionTrace, savedAt savedURL: URL, redaction: DiagnosticExportRedaction) throws -> URL {
        guard redaction.isEnabled else { return savedURL }
        let redactedSession = SessionTraceRedactor(redaction: redaction).redacting(session)
        let redactedURL = FileManager.default.temporaryDirectory.appendingPathComponent(savedURL.lastPathComponent)
        try SessionTraceJSONCodec.encode(redactedSession).write(to: redactedURL, options: .atomic)
        return redactedURL
    }
}
