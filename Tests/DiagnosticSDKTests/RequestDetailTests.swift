import XCTest
@testable import DiagnosticSDK

@MainActor
final class RequestDetailTests: XCTestCase {

    func testFailedInteractionOpensOnTheResponseTab() {
        let viewModel = NetworkInteractionDetailViewModel(archivedInteraction: Self.interaction(status: 500))

        XCTAssertEqual(viewModel.selectedTab, .response)
    }

    func testSuccessfulInteractionOpensOnTheSummaryTab() {
        let viewModel = NetworkInteractionDetailViewModel(archivedInteraction: Self.interaction(status: 200))

        XCTAssertEqual(viewModel.selectedTab, .summary)
    }

    func testRequestReportIsReadableText() throws {
        let reportURL = try SessionReportWriter.writeRequestReport(of: Self.interaction(status: 201), redactor: .disabled)
        defer { try? FileManager.default.removeItem(at: reportURL) }

        let report = try String(contentsOf: reportURL, encoding: .utf8)

        XCTAssertEqual(reportURL.lastPathComponent, "Request_POST_api.example.com.txt")
        XCTAssertTrue(report.contains("┌─ #1 ─ 201 Created "))
        XCTAssertTrue(report.contains("[201] POST /orders"))
        XCTAssertTrue(report.contains("Base URL  https://api.example.com"))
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

    private static func interaction(status: Int) -> NetworkInteraction {
        var interaction = NetworkInteraction(
            request: RequestDetails(url: "https://api.example.com/orders", method: "POST", headers: [:], bodyBase64: nil, bodySizeBytes: 0)
        )
        interaction.response = ResponseDetails(status: status, headers: [:], bodyBase64: nil, bodySizeBytes: 0, errorDescription: nil)
        return interaction
    }
}
