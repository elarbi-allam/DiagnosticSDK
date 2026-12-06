import Foundation

enum RedactedTraceFileWriter {
    static func shareableFile(for session: SessionTrace, savedAt savedURL: URL, redactor: SessionTraceRedactor) throws -> URL {
        guard redactor.isEnabled else { return savedURL }
        let redactedSession = redactor.redacting(session)
        let redactedURL = FileManager.default.temporaryDirectory.appendingPathComponent(savedURL.lastPathComponent)
        try SessionTraceJSONCodec.encode(redactedSession).write(to: redactedURL, options: .atomic)
        return redactedURL
    }
}
