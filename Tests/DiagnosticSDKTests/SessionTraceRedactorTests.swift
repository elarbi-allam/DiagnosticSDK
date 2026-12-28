import XCTest
@testable import DiagnosticSDK

final class SessionTraceRedactorTests: XCTestCase {

    private let redactor = SessionTraceRedactor(redaction: .standard, invalidatesTokenSignatures: false)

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

        let redacted = SessionTraceRedactor.disabled.redacting(interaction)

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

        let reportURL = try SessionReportWriter.writeReport(of: session, format: .plainText, redactor: redactor)
        defer { try? FileManager.default.removeItem(at: reportURL) }
        let report = try String(contentsOf: reportURL, encoding: .utf8)

        XCTAssertFalse(report.contains("eyJhbGci"))
    }

    func testSharingByDefaultMasksNothingAndOnlyInvalidatesTokenSignatures() throws {
        let configuration = DiagnosticConfiguration()
        let sharingRedactor = SessionTraceRedactor(
            redaction: configuration.exportRedaction,
            invalidatesTokenSignatures: configuration.invalidatesTokensWhenSharing
        )
        let token = Self.signedToken()

        let shared = sharingRedactor.redacting(makeInteraction(
            url: "https://api.example.com/feed?access_token=\(token)&page=2",
            requestHeaders: ["Authorization": "Bearer \(token)", "Cookie": "session=\(token); theme=dark", "X-API-Key": "k-123"],
            requestBody: #"{"password":"s3cret"}"#,
            responseBody: #"{"access_token":"\#(token)","name":"Ada"}"#
        ))

        let invalidatedToken = Self.signedToken(signature: SignedTokenInvalidator.invalidatedSignature)
        XCTAssertEqual(configuration.exportRedaction, .disabled)
        XCTAssertTrue(configuration.invalidatesTokensWhenSharing)
        XCTAssertEqual(shared.request.url, "https://api.example.com/feed?access_token=\(invalidatedToken)&page=2")
        XCTAssertEqual(shared.request.headers?["Authorization"], "Bearer \(invalidatedToken)")
        XCTAssertEqual(shared.request.headers?["Cookie"], "session=\(invalidatedToken); theme=dark")
        XCTAssertEqual(shared.request.headers?["X-API-Key"], "k-123")
        XCTAssertEqual(shared.request.bodyBase64, #"{"password":"s3cret"}"#)
        XCTAssertEqual(try XCTUnwrap(shared.response?.bodyBase64), #"{"access_token":"\#(invalidatedToken)","name":"Ada"}"#)
    }

    func testPlainStartUsesAConfigurationThatInvalidatesTokensWithoutMasking() {
        let plainStartConfiguration = DiagnosticConfiguration()

        XCTAssertTrue(plainStartConfiguration.invalidatesTokensWhenSharing)
        XCTAssertEqual(plainStartConfiguration.exportRedaction, .disabled)
    }

    func testCopiedCapturedTextCarriesInvalidatedTokens() {
        let copiedCommand = "curl -H 'Authorization: Bearer \(Self.signedToken())' https://api.example.com/me"

        let shareableText = DiagnosticPasteboard.shareableText(of: copiedCommand)

        let invalidatedToken = Self.signedToken(signature: SignedTokenInvalidator.invalidatedSignature)
        XCTAssertEqual(shareableText, "curl -H 'Authorization: Bearer \(invalidatedToken)' https://api.example.com/me")
    }

    func testTokensStayValidWhenInvalidationIsTurnedOff() {
        let token = Self.signedToken()
        let interaction = makeInteraction(requestHeaders: ["Authorization": "Bearer \(token)"])

        let shared = SessionTraceRedactor(redaction: .disabled, invalidatesTokenSignatures: false).redacting(interaction)

        XCTAssertEqual(shared.request.headers?["Authorization"], "Bearer \(token)")
    }

    func testCustomFilterReplacesTheStandardListAndOtherTokensAreStillInvalidated() {
        let token = Self.signedToken()
        let customRedaction = DiagnosticExportRedaction(headerNames: ["X-Session"])
        let interaction = makeInteraction(requestHeaders: ["X-Session": "abc", "Authorization": "Bearer \(token)", "Cookie": "sid=1"])

        let shared = SessionTraceRedactor(redaction: customRedaction, invalidatesTokenSignatures: true).redacting(interaction)

        XCTAssertEqual(shared.request.headers?["X-Session"], SessionTraceRedactor.mask)
        XCTAssertEqual(shared.request.headers?["Cookie"], "sid=1")
        XCTAssertEqual(shared.request.headers?["Authorization"], "Bearer \(Self.signedToken(signature: SignedTokenInvalidator.invalidatedSignature))")
    }

    func testFilteredTokenIsMaskedRatherThanInvalidated() {
        let interaction = makeInteraction(requestHeaders: ["Authorization": "Bearer \(Self.signedToken())"])

        let shared = SessionTraceRedactor(redaction: .standard, invalidatesTokenSignatures: true).redacting(interaction)

        XCTAssertEqual(shared.request.headers?["Authorization"], SessionTraceRedactor.mask)
    }

    func testOnlySignedTokensAreInvalidated() {
        let encryptedToken = "\(Self.base64URL(#"{"alg":"RSA-OAEP","enc":"A256GCM"}"#)).a1b2.c3d4.e5f6.g7h8"
        let unsignedToken = "\(Self.base64URL(#"{"alg":"none"}"#)).\(Self.base64URL(#"{"sub":"42"}"#)).x1y2"
        let notAToken = "eyJub3Rqc29u.version.1"
        let text = "\(encryptedToken) \(unsignedToken) \(notAToken) 1.2.3"

        XCTAssertEqual(SignedTokenInvalidator.invalidatingSignatures(in: text), text)
    }

    func testInvalidatingTokensTwiceGivesTheSameText() {
        let text = "Bearer \(Self.signedToken())"
        let invalidatedOnce = SignedTokenInvalidator.invalidatingSignatures(in: text)

        XCTAssertNotEqual(invalidatedOnce, text)
        XCTAssertEqual(SignedTokenInvalidator.invalidatingSignatures(in: invalidatedOnce), invalidatedOnce)
    }

    func testPercentEncodedTokensAreInvalidated() {
        let invalidatedToken = Self.signedToken(signature: SignedTokenInvalidator.invalidatedSignature)

        XCTAssertEqual(
            SignedTokenInvalidator.invalidatingSignatures(in: "auth=Bearer%20\(Self.signedToken())%3B"),
            "auth=Bearer%20\(invalidatedToken)%3B"
        )
    }

    func testTokensAttachedToOtherTextAreInvalidated() {
        let token = Self.signedToken()
        let invalidatedToken = Self.signedToken(signature: SignedTokenInvalidator.invalidatedSignature)
        let contexts: [(before: String, after: String)] = [
            (#"{"message":"Token:\n"#, #""}"#),
            (#"{"message":"Token:\t"#, #""}"#),
            (#"{"message":"Token:\u0020"#, #""}"#),
            ("jwt_", ""),
            ("s-", ""),
            ("api.v1.", ""),
            ("", ".extra"),
            ("Token ", ".")
        ]

        for context in contexts {
            XCTAssertEqual(
                SignedTokenInvalidator.invalidatingSignatures(in: context.before + token + context.after),
                context.before + invalidatedToken + context.after
            )
        }
    }

    func testTokensWithPercentEncodedDotsAreInvalidated() {
        for encodedDot in ["%2E", "%2e"] {
            let token = Self.signedToken().replacingOccurrences(of: ".", with: encodedDot)
            let invalidatedToken = Self.signedToken(signature: SignedTokenInvalidator.invalidatedSignature)
                .replacingOccurrences(of: ".", with: encodedDot)

            XCTAssertEqual(SignedTokenInvalidator.invalidatingSignatures(in: "auth=\(token)&page=2"), "auth=\(invalidatedToken)&page=2")
        }
    }

    func testEveryTokenOfATextIsInvalidated() {
        let invalidatedToken = Self.signedToken(signature: SignedTokenInvalidator.invalidatedSignature)

        XCTAssertEqual(
            SignedTokenInvalidator.invalidatingSignatures(in: "é🙂 \(Self.signedToken()) jwt_\(Self.signedToken()) é"),
            "é🙂 \(invalidatedToken) jwt_\(invalidatedToken) é"
        )
    }

    func testATokenWithALargePayloadIsInvalidated() {
        let signedContent = "\(Self.base64URL(#"{"alg":"HS256"}"#)).\(String(repeating: "a", count: 1_500_000))"

        let invalidatedText = SignedTokenInvalidator.invalidatingSignatures(in: "\(signedContent).c2lnbmF0dXJl")

        XCTAssertTrue(invalidatedText == "\(signedContent).\(SignedTokenInvalidator.invalidatedSignature)")
    }

    func testTokensOfABodyThatIsNotUTF8AreInvalidatedWithoutChangingTheOtherBytes() throws {
        let sharingRedactor = SessionTraceRedactor(redaction: .disabled, invalidatesTokenSignatures: true)
        let everyByte = Data(UInt8.min...UInt8.max)
        let body = everyByte + Data(" \(Self.signedToken()) ".utf8) + everyByte
        let invalidatedToken = Self.signedToken(signature: SignedTokenInvalidator.invalidatedSignature)
        var interaction = makeInteraction()
        interaction.response = makeResponse(status: 200, body: body.base64EncodedString(), bodyEncoding: .base64)

        let sharedResponse = try XCTUnwrap(sharingRedactor.redacting(interaction).response)

        XCTAssertEqual(sharedResponse.bodyEncoding, .base64)
        XCTAssertEqual(sharedResponse.bodyData, everyByte + Data(" \(invalidatedToken) ".utf8) + everyByte)
    }

    func testABase64BodyWithoutTokenIsKeptUnchanged() {
        let sharingRedactor = SessionTraceRedactor(redaction: .disabled, invalidatesTokenSignatures: true)
        let encodedBody = Data(UInt8.min...UInt8.max).base64EncodedString()
        var interaction = makeInteraction()
        interaction.response = makeResponse(status: 200, body: encodedBody, bodyEncoding: .base64)

        XCTAssertEqual(sharingRedactor.redacting(interaction).response?.bodyBase64, encodedBody)
    }

    func testReportSummaryOfFailedRequestsCarriesNoValidToken() throws {
        let token = Self.signedToken()
        var rejectedRequest = makeInteraction(url: "https://api.example.com/reset/\(token)")
        rejectedRequest.response = makeResponse(status: 401)
        var unreachableRequest = makeInteraction()
        unreachableRequest.response = makeResponse(status: 0, errorDescription: "Rejected \(token)")
        var session = SessionTrace()
        let screen = ScreenNode(name: "Login")
        screen.networkInteractions = [rejectedRequest, unreachableRequest]
        session.screens = [screen]
        let sharingRedactor = SessionTraceRedactor(redaction: .disabled, invalidatesTokenSignatures: true)

        let summary = SessionReportSummary(session: session, redactor: sharingRedactor)

        XCTAssertEqual(summary.failedRequests.count, 2)
        XCTAssertFalse(summary.failedRequests.contains { $0.path.contains(token) || $0.reason.contains(token) })
        XCTAssertEqual(
            sharingRedactor.redacting(unreachableRequest).response?.errorDescription,
            "Rejected \(Self.signedToken(signature: SignedTokenInvalidator.invalidatedSignature))"
        )
    }

    func testAResponseBodyWithoutRecordedEncodingIsRedacted() {
        var interaction = makeInteraction()
        interaction.response = makeResponse(status: 200, body: #"{"token":"abc"}"#)

        XCTAssertEqual(redactor.redacting(interaction).response?.bodyBase64, #"{"token":"***"}"#)
    }

    func testAJSONBodyThatCannotBeReadIsMaskedEntirely() {
        let redacted = redactor.redacting(makeInteraction(responseBody: #"{"token":"abc","#))

        XCTAssertEqual(redacted.response?.bodyBase64, "***")
    }

    func testEveryJSONLineIsMasked() {
        let redacted = redactor.redacting(makeInteraction(
            requestHeaders: ["Content-Type": "application/x-ndjson"],
            requestBody: "{\"token\":\"a\"}\n{\"name\":\"Ada\"}\n"
        ))

        XCTAssertEqual(redacted.request.bodyBase64, "{\"token\":\"***\"}\n{\"name\":\"Ada\"}\n")
    }

    func testSensitiveParametersOfURLHeadersAreMasked() {
        let redacted = redactor.redacting(makeInteraction(requestHeaders: ["Referer": "https://example.com/?page=2&access_token=abc"]))

        XCTAssertEqual(redacted.request.headers?["Referer"], "https://example.com/?page=2&access_token=***")
    }

    func testADeeplyNestedBodyIsRedactedOnABackgroundQueue() {
        let depth = DiagnosticJSONParser.maximumNestingDepth - 1
        let body = String(repeating: "[", count: depth) + #"{"token":"abc"}"# + String(repeating: "]", count: depth)
        let interaction = makeInteraction(responseBody: body)
        let redacted = expectation(description: "Body redacted")

        DispatchQueue(label: "redaction").async { [redactor] in
            XCTAssertEqual(redactor.redacting(interaction).response?.bodyBase64?.contains("abc"), false)
            redacted.fulfill()
        }

        wait(for: [redacted], timeout: 10)
    }

    func testAnUnreadableTraceIsNeverShared() throws {
        let traceURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        try Data(#"{"token":"abc""#.utf8).write(to: traceURL)
        defer { try? FileManager.default.removeItem(at: traceURL) }

        XCTAssertThrowsError(try SessionHistoryFileService.createShareableTraceFile(from: traceURL, redactor: redactor))
        XCTAssertEqual(try SessionHistoryFileService.createShareableTraceFile(from: traceURL, redactor: .disabled), traceURL)
    }

    private func makeResponse(status: Int, body: String? = nil, errorDescription: String? = nil, bodyEncoding: CapturedBodyEncoding? = nil) -> ResponseDetails {
        ResponseDetails(
            status: status,
            headers: ["Content-Type": "application/json"],
            bodyBase64: body,
            bodySizeBytes: body?.utf8.count ?? 0,
            errorDescription: errorDescription,
            bodyEncoding: bodyEncoding
        )
    }

    private static func signedToken(signature: String = "c2lnbmF0dXJlLWJ5dGVz_x-9") -> String {
        "\(base64URL(#"{"alg":"HS256","typ":"JWT"}"#)).\(base64URL(#"{"sub":"42","name":"Ada"}"#)).\(signature)"
    }

    private static func base64URL(_ text: String) -> String {
        Data(text.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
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
