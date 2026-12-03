import XCTest
@testable import DiagnosticSDK

final class SessionTraceRedactorTests: XCTestCase {

    private let redactor = SessionTraceRedactor(redaction: .standard)

    func testSensitiveHeadersAreMaskedAndOthersKept() {
        let redacted = redactor.redacting(makeInteraction(requestHeaders: [
            "Authorization": "Bearer eyJhbGci",
            "X-API-Key": "k-123",
            "Accept": "application/json"
        ]))

        XCTAssertEqual(redacted.request.headers?["Authorization"], "***")
        XCTAssertEqual(redacted.request.headers?["X-API-Key"], "***")
        XCTAssertEqual(redacted.request.headers?["Accept"], "application/json")
    }

    func testSensitiveQueryParametersAreMasked() {
        let redacted = redactor.redacting(makeInteraction(url: "https://api.example.com/feed?page=2&access_token=abc&apiKey=xyz"))

        XCTAssertEqual(redacted.request.url, "https://api.example.com/feed?page=2&access_token=***&apiKey=***")
    }

    func testNestedJSONFieldsAreMaskedWhateverTheirCase() throws {
        let redacted = redactor.redacting(makeInteraction(
            responseBody: #"{"user":{"name":"Ada","accessToken":"abc","refresh_token":"def"},"items":[{"token":"t1"}],"expires":3600}"#
        ))

        let body = try XCTUnwrap(redacted.response?.bodyBase64)
        XCTAssertEqual(body, #"{"user":{"name":"Ada","accessToken":"***","refresh_token":"***"},"items":[{"token":"***"}],"expires":3600}"#)
    }

    func testJSONBodyWithoutSensitiveFieldsIsKeptByteForByte() {
        let originalBody = "{\n  \"name\" : \"Ada\"\n}"

        let redacted = redactor.redacting(makeInteraction(responseBody: originalBody))

        XCTAssertEqual(redacted.response?.bodyBase64, originalBody)
    }

    func testFormBodyFieldsAreMasked() {
        let redacted = redactor.redacting(makeInteraction(
            requestHeaders: ["Content-Type": "application/x-www-form-urlencoded"],
            requestBody: "username=ada&password=s3cret&client_secret=xyz"
        ))

        XCTAssertEqual(redacted.request.bodyBase64, "username=ada&password=***&client_secret=***")
    }

    func testDisabledRedactionKeepsEveryValue() {
        let interaction = makeInteraction(
            url: "https://api.example.com/feed?token=abc",
            requestHeaders: ["Authorization": "Bearer eyJhbGci"]
        )

        let redacted = SessionTraceRedactor(redaction: .disabled).redacting(interaction)

        XCTAssertEqual(redacted.request.url, interaction.request.url)
        XCTAssertEqual(redacted.request.headers, interaction.request.headers)
    }

    func testRedactedSessionKeepsScreensAndIdentifiers() {
        var session = SessionTrace()
        let screen = ScreenNode(name: "Login")
        let interaction = makeInteraction(requestHeaders: ["Cookie": "sid=1"])
        screen.networkInteractions = [interaction]
        session.screens = [screen]

        let redacted = redactor.redacting(session)

        XCTAssertEqual(redacted.sessionId, session.sessionId)
        XCTAssertEqual(redacted.screens.first?.id, screen.id)
        XCTAssertEqual(redacted.screens.first?.networkInteractions.first?.id, interaction.id)
        XCTAssertEqual(redacted.screens.first?.networkInteractions.first?.request.headers?["Cookie"], "***")
        XCTAssertEqual(screen.networkInteractions.first?.request.headers?["Cookie"], "sid=1")
    }

    func testReportOfASharedSessionMasksTokens() throws {
        var session = SessionTrace()
        let screen = ScreenNode(name: "Login")
        screen.networkInteractions = [makeInteraction(requestHeaders: ["Authorization": "Bearer eyJhbGci"])]
        session.screens = [screen]

        let reportURL = try SessionReportWriter.writeReport(of: session, format: .plainText, redaction: .standard)
        defer { try? FileManager.default.removeItem(at: reportURL) }
        let report = try String(contentsOf: reportURL, encoding: .utf8)

        XCTAssertFalse(report.contains("eyJhbGci"))
    }

    private func makeInteraction(
        url: String = "https://api.example.com/login",
        requestHeaders: [String: String] = [:],
        requestBody: String? = nil,
        responseBody: String? = nil
    ) -> NetworkInteraction {
        var interaction = NetworkInteraction(request: RequestDetails(
            url: url,
            method: "POST",
            headers: requestHeaders,
            bodyBase64: requestBody,
            bodySizeBytes: requestBody?.utf8.count ?? 0,
            bodyEncoding: requestBody == nil ? nil : .text
        ))
        interaction.response = ResponseDetails(
            status: 200,
            headers: ["Content-Type": "application/json", "Set-Cookie": "sid=1"],
            bodyBase64: responseBody,
            bodySizeBytes: responseBody?.utf8.count ?? 0,
            errorDescription: nil,
            bodyEncoding: responseBody == nil ? nil : .text
        )
        return interaction
    }
}
