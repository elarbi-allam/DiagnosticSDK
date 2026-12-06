import Foundation
import os

public final class ConsoleStore: NetworkStoreProtocol {

    struct LogLine: Equatable {
        let summary: String
        let path: String
        let details: String

        var text: String {
            "\(summary) \(path) · \(details)"
        }
    }

    private static let logger = Logger(subsystem: "com.diagnosticsdk", category: "Network")

    public init() {}

    public func save(event: NetworkEvent) {
        let configuration = DiagnosticConfiguration.current
        guard configuration.logsRequestsToConsole else { return }
        let logLine = Self.logLine(of: event)
        let logType: OSLogType = event.response.map { (200..<400).contains($0.statusCode) } == true ? .info : .error
        if configuration.logsRequestPathsPublicly {
            Self.logger.log(level: logType, "\(logLine.summary, privacy: .public) \(logLine.path, privacy: .public) · \(logLine.details, privacy: .public)")
        } else {
            Self.logger.log(level: logType, "\(logLine.summary, privacy: .public) \(logLine.path, privacy: .private) · \(logLine.details, privacy: .public)")
        }
    }

    static func logLine(of event: NetworkEvent) -> LogLine {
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
        return LogLine(
            summary: "[DiagnosticSDK] \(outcome) \(event.request.method.uppercased())",
            path: path,
            details: details.joined(separator: " · ")
        )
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
