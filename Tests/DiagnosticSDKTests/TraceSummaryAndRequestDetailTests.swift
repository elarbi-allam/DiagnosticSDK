import XCTest
@testable import DiagnosticSDK

@MainActor
final class TraceSummaryAndRequestDetailTests: XCTestCase {

    func testSummaryCountsRequestsFailuresAndSpannedDuration() {
        let screen = ScreenNode(name: "Home")
        screen.networkInteractions = [
            Self.interaction(status: 200, startedAt: Date(timeIntervalSince1970: 100), durationMs: 500),
            Self.interaction(status: 404, startedAt: Date(timeIntervalSince1970: 130), durationMs: 2_000)
        ]
        var session = SessionTrace()
        session.screens = [screen]

        let summary = DiagnosticTraceSummary(session: session)

        XCTAssertEqual(summary.requestCount, 2)
        XCTAssertEqual(summary.failedRequestCount, 1)
        XCTAssertEqual(summary.durationSeconds, 32)
        XCTAssertEqual(summary.appVersion, session.metadata.appVersion)
    }

    func testSummaryIsStoredWithTheTraceFileAndListedBack() throws {
        let session = SessionTrace()
        let traceFileURL = FileManager.default.temporaryDirectory.appendingPathComponent("Dx_\(UUID().uuidString.prefix(7)).json")
        try Data("{}".utf8).write(to: traceFileURL)
        defer { try? FileManager.default.removeItem(at: traceFileURL) }

        SessionHistoryFileService.writeTraceSummary(DiagnosticTraceSummary(session: session), toTraceFileAt: traceFileURL)

        XCTAssertEqual(SessionHistoryFileService.traceSummary(ofTraceFileAt: traceFileURL), DiagnosticTraceSummary(session: session))
    }

    func testFailedInteractionOpensOnTheResponseTab() {
        let viewModel = NetworkInteractionDetailViewModel(archivedInteraction: Self.interaction(status: 500))

        XCTAssertEqual(viewModel.selectedTab, .response)
    }

    func testSuccessfulInteractionOpensOnTheSummaryTab() {
        let viewModel = NetworkInteractionDetailViewModel(archivedInteraction: Self.interaction(status: 200))

        XCTAssertEqual(viewModel.selectedTab, .summary)
    }

    func testRequestReportIsReadableText() throws {
        let reportURL = try SessionReportWriter.writeRequestReport(of: Self.interaction(status: 201), redaction: .disabled)
        defer { try? FileManager.default.removeItem(at: reportURL) }

        let report = try String(contentsOf: reportURL, encoding: .utf8)

        XCTAssertEqual(reportURL.lastPathComponent, "Request_POST_api.example.com.txt")
        XCTAssertTrue(report.contains("POST https://api.example.com/orders"))
        XCTAssertTrue(report.contains("Status 201 Created"))
    }

    func testRequestURLIsSplitIntoCopyableParts() {
        let parts = RequestURLParts(urlString: "https://api.example.com:8443/v2/accounts/42?currency=MAD&from=2026-11-01&flag")

        XCTAssertEqual(parts?.baseURL, "https://api.example.com:8443")
        XCTAssertEqual(parts?.path, "/v2/accounts/42")
        XCTAssertEqual(parts?.queryParameters.map(\.name), ["currency", "from", "flag"])
        XCTAssertEqual(parts?.queryParameters.map(\.value), ["MAD", "2026-11-01", ""])
        XCTAssertEqual(RequestURLParts(urlString: "https://api.example.com")?.path, "/")
        XCTAssertNil(RequestURLParts(urlString: "not a url"))
    }

    private static func interaction(status: Int, startedAt: Date = Date(timeIntervalSince1970: 0), durationMs: Int = 120) -> NetworkInteraction {
        var interaction = NetworkInteraction(
            request: RequestDetails(url: "https://api.example.com/orders", method: "POST", headers: [:], bodyBase64: nil, bodySizeBytes: 0),
            startedAt: startedAt
        )
        interaction.durationMs = durationMs
        interaction.response = ResponseDetails(status: status, headers: [:], bodyBase64: nil, bodySizeBytes: 0, errorDescription: nil)
        return interaction
    }
}
