import Foundation
import os

public final class ConsoleStore: NetworkStoreProtocol {

    private static let logger = Logger(subsystem: "com.diagnosticsdk", category: "Network")

    public init() {}

    public func save(event: NetworkEvent) {
        guard DiagnosticConfiguration.current.logsRequestsToConsole else { return }
        let logLine = Self.logLine(of: event)
        if event.response.map({ (200..<400).contains($0.statusCode) }) == true {
            Self.logger.info("\(logLine, privacy: .public)")
        } else {
            Self.logger.error("\(logLine, privacy: .public)")
        }
    }

    static func logLine(of event: NetworkEvent) -> String {
        let requestURL = URL(string: event.request.url)
        let path = requestURL.map { $0.path.isEmpty ? "/" : $0.path } ?? event.request.url
        var details = [requestURL?.host, event.durationMs.map(Self.formattedDuration)].compactMap { $0 }
        if let response = event.response, response.statusCode > 0 {
            details.append(CapturedBodyPresentation.formattedByteCount(response.bodySizeBytes))
        } else if let errorDescription = event.response?.errorDescription {
            details.append(errorDescription)
        }
        if event.replayedRecordingID != nil {
            details.append("replayed")
        }
        let outcome = Self.outcome(of: event.response)
        return "[DiagnosticSDK] \(outcome) \(event.request.method.uppercased()) \(path) · \(details.joined(separator: " · "))"
    }

    private static func outcome(of response: ResponseModel?) -> String {
        guard let response, response.statusCode > 0 else { return "✗ FAILED" }
        return (200..<400).contains(response.statusCode) ? "✓ \(response.statusCode)" : "✗ \(response.statusCode)"
    }

    private static func formattedDuration(_ durationMs: Int) -> String {
        durationMs < 1_000
            ? "\(durationMs) ms"
            : String(format: "%.1f s", locale: Locale(identifier: "en_US_POSIX"), Double(durationMs) / 1_000)
    }
}
