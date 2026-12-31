import XCTest
@testable import DiagnosticSDK

final class SessionReportWriterTests: XCTestCase {

    func testPlainTextReportListsRequestsWithFormattedBodies() throws {
        let reportURL = try SessionReportWriter.writeReport(of: makeSession(), format: .plainText, redactor: .disabled)
        defer { try? FileManager.default.removeItem(at: reportURL) }

        let report = try String(contentsOf: reportURL, encoding: .utf8)

        XCTAssertEqual(reportURL.pathExtension, "txt")
        XCTAssertTrue(report.contains("Requests  2 on 1 screen"))
        XCTAssertTrue(report.contains("Status    2xx 1   5xx 1"))
        XCTAssertTrue(report.contains("┌─ #1 ─ 200 OK "))
        XCTAssertTrue(report.contains("[200] POST /token"))
        XCTAssertTrue(report.contains("username = ada@example.com"))
        XCTAssertTrue(report.contains("\"name\": \"Ada\""))
        XCTAssertTrue(report.contains("┌─ #2 ─ 500 Internal Server Error "))
        XCTAssertTrue(report.contains("lang = en"))
        XCTAssertTrue(report.contains("#2  500 Internal Server Error  /page"))
    }

    func testPlainTextReportKeepsEveryFramedLineAlignedAndLongValuesComplete() throws {
        let longToken = String(repeating: "abcdefghij", count: 30)
        let session = makeSession(additionalTokenRequestHeaders: ["Authorization": "Bearer \(longToken)"])
        let reportURL = try SessionReportWriter.writeReport(of: session, format: .plainText, redactor: .disabled)
        defer { try? FileManager.default.removeItem(at: reportURL) }

        let lines = try String(contentsOf: reportURL, encoding: .utf8).components(separatedBy: .newlines)
        let framedLines = lines.filter { line in ["│", "┌", "├", "└", "|", "+"].contains { line.hasPrefix($0) } }

        XCTAssertFalse(framedLines.isEmpty)
        XCTAssertTrue(framedLines.allSatisfy { $0.count == PlainTextReportLayout.lineWidth })
        XCTAssertTrue(lines.allSatisfy { $0.count <= PlainTextReportLayout.lineWidth })
        let wrappedToken = lines
            .filter { $0.contains("Authorization") || $0.contains("↳") }
            .map { $0.replacingOccurrences(of: "│", with: "").replacingOccurrences(of: "↳", with: "").replacingOccurrences(of: " ", with: "") }
            .joined()
        XCTAssertTrue(wrappedToken.contains(longToken))
    }

    func testLongReportsKeepEveryRequestInOrder() throws {
        let screen = ScreenNode(name: "OrdersViewController")
        screen.networkInteractions = (1...50).map { number in
            NetworkInteraction(request: RequestDetails(
                url: "https://example.com/orders/\(number)",
                method: "GET",
                headers: nil,
                bodyBase64: nil,
                bodySizeBytes: 0
            ))
        }
        var session = SessionTrace()
        session.screens = [screen]

        for format in [SessionReportFormat.plainText, .html] {
            let reportURL = try SessionReportWriter.writeReport(of: session, format: format, redactor: .disabled)
            defer { try? FileManager.default.removeItem(at: reportURL) }
            let renderer = format.renderer
            let expectedReport = [
                renderer.renderDocumentStart(SessionReportSummary(session: session, redactor: .disabled)),
                renderer.renderScreenStart(SessionReportScreenHeader(number: 1, screen: screen))
            ] + screen.networkInteractions.enumerated().map {
                renderer.renderEntry(SessionReportEntry(number: $0.offset + 1, interaction: $0.element))
            } + [renderer.renderScreenEnd(), renderer.renderDocumentEnd()]

            XCTAssertEqual(try String(contentsOf: reportURL, encoding: .utf8), expectedReport.joined())
        }
    }

    func testPlainTextReportShowsTheSDKVersionOnlyWhenOneIsSet() {
        let summary = SessionReportSummary(session: makeSession(), redactor: .disabled)
        let unversionedTitleLine = PlainTextSessionReportRenderer(sdkVersion: "")
            .renderDocumentStart(summary)
            .components(separatedBy: .newlines)
            .first { $0.contains("Network session report") }
        let versionedTitleLine = PlainTextSessionReportRenderer(sdkVersion: "2.0.0")
            .renderDocumentStart(summary)
            .components(separatedBy: .newlines)
            .first { $0.contains("Network session report") }

        XCTAssertEqual(unversionedTitleLine?.contains(" v"), false)
        XCTAssertEqual(versionedTitleLine?.contains("v2.0.0"), true)
        XCTAssertEqual(unversionedTitleLine?.count, PlainTextReportLayout.lineWidth)
        XCTAssertEqual(versionedTitleLine?.count, PlainTextReportLayout.lineWidth)
    }

    func testReportsShowTheRecordingAndGeneratingSDKVersions() throws {
        let olderMetadata = Data(#"{"appVersion":"1.0","osVersion":"17.0","deviceModel":"iPhone15,2"}"#.utf8)
        var session = makeSession()
        session.metadata = try JSONDecoder().decode(TraceMetadata.self, from: olderMetadata)
        let summary = SessionReportSummary(session: session, redactor: .disabled)
        let htmlRenderer = HTMLSessionReportRenderer(sdkVersion: "9.8.7")

        XCTAssertTrue(PlainTextSessionReportRenderer().renderDocumentStart(summary).contains("Recorded with : -"))
        XCTAssertTrue(htmlRenderer.renderDocumentStart(summary).contains("<dt>Recorded with</dt><dd class=\"is-missing\">-</dd>"))
        XCTAssertTrue(htmlRenderer.renderDocumentEnd().contains("Generated by DiagnosticSDK 9.8.7"))
    }

    func testReportsGroupTheSessionDetailsByRole() {
        let summary = SessionReportSummary(session: makeSession(), redactor: .disabled)
        let plainText = PlainTextSessionReportRenderer().renderDocumentStart(summary)
        let html = HTMLSessionReportRenderer().renderDocumentStart(summary)

        for role in SessionDetailsRole.allCases {
            XCTAssertTrue(plainText.contains("─ \(role.rawValue.uppercased()) ─"))
            XCTAssertTrue(html.contains("<h2>\(role.rawValue)</h2>"))
        }
    }

    func testPlainTextReportShortensLongHostsAndScreensToKeepItsTablesAligned() {
        var session = SessionTrace()
        let screen = ScreenNode(name: String(repeating: "Beneficiary", count: 8) + "ViewController")
        screen.networkInteractions = [NetworkInteraction(request: RequestDetails(
            url: "https://\(String(repeating: "a", count: 80)).example.com/orders",
            method: "GET",
            headers: nil,
            bodyBase64: nil,
            bodySizeBytes: 0
        ))]
        session.screens = [screen]

        let lines = PlainTextSessionReportRenderer()
            .renderDocumentStart(SessionReportSummary(session: session, redactor: .disabled))
            .components(separatedBy: .newlines)

        XCTAssertTrue(lines.allSatisfy { $0.count <= PlainTextReportLayout.lineWidth })
        XCTAssertTrue(lines.contains { $0.contains("aaa.example.com") && $0.contains("...") })
        XCTAssertTrue(lines.contains { $0.contains("BeneficiaryViewController") && $0.contains("...") })
    }

    func testHTMLReportEscapesMarkupFollowedByACombiningCharacter() throws {
        let session = makeSession(additionalTokenRequestHeaders: ["X-Note": "<\u{301}img src=x onerror=alert(1)>\u{301}"])
        let reportURL = try SessionReportWriter.writeReport(of: session, format: .html, redactor: .disabled)
        defer { try? FileManager.default.removeItem(at: reportURL) }

        let report = try String(contentsOf: reportURL, encoding: .utf8)

        XCTAssertNil(report.range(of: "<\u{301}img", options: .literal))
        XCTAssertNotNil(report.range(of: "&lt;\u{301}img", options: .literal))
    }

    func testHTMLReportMarksBodySyntaxForStructuredPresentation() throws {
        let reportURL = try SessionReportWriter.writeReport(of: makeSession(), format: .html, redactor: .disabled)
        defer { try? FileManager.default.removeItem(at: reportURL) }

        let report = try String(contentsOf: reportURL, encoding: .utf8)

        XCTAssertTrue(report.contains("data-language=\"form-fields\">username = ada@example.com</pre>"))
        XCTAssertTrue(report.contains("data-language=\"markup\">&lt;b&gt;bold&lt;/b&gt;</pre>"))
        XCTAssertTrue(report.contains("function parseJSONTree("))
    }

    func testHTMLReportSplitsRequestURLIntoParts() throws {
        let reportURL = try SessionReportWriter.writeReport(of: makeSession(), format: .html, redactor: .disabled)
        defer { try? FileManager.default.removeItem(at: reportURL) }

        let report = try String(contentsOf: reportURL, encoding: .utf8)

        XCTAssertTrue(report.contains("<span class=\"row-path\">/page</span>"))
        XCTAssertTrue(report.contains("<span>2 params</span>"))
        XCTAssertTrue(report.contains("<dt>lang</dt><dd><span class=\"value\">en</span></dd><dt>tab</dt><dd><span class=\"value\">home</span></dd>"))
        XCTAssertTrue(report.contains("data-base-url=\"https://example.com\""))
        XCTAssertTrue(report.contains("data-tab=\"response\""))
    }

    func testHTMLReportEscapesContentAndMarksJSONBodies() throws {
        let reportURL = try SessionReportWriter.writeReport(of: makeSession(), format: .html, redactor: .disabled)
        defer { try? FileManager.default.removeItem(at: reportURL) }

        let report = try String(contentsOf: reportURL, encoding: .utf8)

        XCTAssertEqual(reportURL.pathExtension, "html")
        XCTAssertTrue(report.hasPrefix("<!doctype html>"))
        XCTAssertTrue(report.contains("&lt;b&gt;bold&lt;/b&gt;"))
        XCTAssertFalse(report.contains("<b>bold</b>"))
        XCTAssertTrue(report.contains("data-language=\"json\""))
        XCTAssertTrue(report.contains("\"name\": \"Ada\""))
        XCTAssertTrue(report.contains("500 Internal Server Error"))
        XCTAssertTrue(report.contains("status-server-error"))
        XCTAssertTrue(report.hasSuffix("</html>\n"))
    }

    private func makeSession(additionalTokenRequestHeaders: [String: String] = [:]) -> SessionTrace {
        var session = SessionTrace()
        let screen = ScreenNode(name: "LoginViewController")
        var tokenRequest = NetworkInteraction(request: RequestDetails(
            url: "https://example.com/token",
            method: "POST",
            headers: ["Content-Type": "application/x-www-form-urlencoded"].merging(additionalTokenRequestHeaders) { current, _ in current },
            bodyBase64: "username=ada%40example.com",
            bodySizeBytes: 26,
            bodyEncoding: .text
        ))
        tokenRequest.response = ResponseDetails(
            status: 200,
            headers: ["Content-Type": "application/json"],
            bodyBase64: #"{"name":"Ada"}"#,
            bodySizeBytes: 14,
            errorDescription: nil,
            bodyEncoding: .text
        )
        var failingRequest = NetworkInteraction(request: RequestDetails(
            url: "https://example.com/page?lang=en&tab=home",
            method: "GET",
            headers: nil,
            bodyBase64: nil,
            bodySizeBytes: 0
        ))
        failingRequest.response = ResponseDetails(
            status: 500,
            headers: ["Content-Type": "text/html"],
            bodyBase64: "<b>bold</b>",
            bodySizeBytes: 11,
            errorDescription: nil,
            bodyEncoding: .text
        )
        screen.networkInteractions = [tokenRequest, failingRequest]
        session.screens = [screen]
        return session
    }
}

final class CurlCommandBuilderTests: XCTestCase {

    func testAMethodContainingShellSyntaxStaysASingleQuotedArgument() {
        let request = RequestDetails(
            url: "https://example.com",
            method: "GET; touch it's",
            headers: nil,
            bodyBase64: nil,
            bodySizeBytes: 0
        )

        XCTAssertEqual(CurlCommandBuilder.command(for: request), #"curl -X 'GET; TOUCH IT'\''S' 'https://example.com'"#)
    }

    func testCommandQuotesHeadersAndBody() {
        let request = RequestDetails(
            url: "https://example.com/token",
            method: "post",
            headers: ["Content-Type": "application/json", "Content-Length": "9"],
            bodyBase64: #"{"a":"it's"}"#,
            bodySizeBytes: 12,
            bodyEncoding: .text
        )

        XCTAssertEqual(
            CurlCommandBuilder.command(for: request),
            #"curl -X POST 'https://example.com/token' -H 'Content-Type: application/json' --data-raw '{"a":"it'\''s"}'"#
        )
    }
}

final class LegacyBodyPresentationTests: XCTestCase {

    func testLegacyPlaceholderIsShownAsNotCaptured() {
        let request = RequestDetails(
            url: "https://example.com/token",
            method: "POST",
            headers: ["Content-Type": "application/x-www-form-urlencoded"],
            bodyBase64: "can't save this type of content: application/x-www-form-urlencoded",
            bodySizeBytes: 66
        )

        guard case .notCaptured = request.formattedBody else {
            return XCTFail("Expected the legacy placeholder to be reported as not captured")
        }
    }
}
