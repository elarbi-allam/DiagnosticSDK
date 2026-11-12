import XCTest
@testable import DiagnosticSDK

final class ReplayRequestFingerprintTests: XCTestCase {

    private let transfersURL = "https://api.example.test/v1/transfers"

    func testQueryItemOrderIsIrrelevant() {
        XCTAssertTrue(matches(
            live: liveRequest(url: transfersURL + "?sort=date&page=2"),
            recorded: recordedRequest(url: transfersURL + "?page=2&sort=date")
        ))
    }

    func testDifferentQueryValueDoesNotMatch() {
        XCTAssertFalse(matches(
            live: liveRequest(url: transfersURL + "?page=3"),
            recorded: recordedRequest(url: transfersURL + "?page=2")
        ))
    }

    func testIgnoredQueryParameterIsNotCompared() {
        let configuration = ReplayMatchingConfiguration(ignoredQueryParameterNames: ["key"])

        XCTAssertTrue(matches(
            live: liveRequest(url: transfersURL + "?page=2&key=live"),
            recorded: recordedRequest(url: transfersURL + "?page=2&key=recorded"),
            configuration: configuration
        ))
    }

    func testHeadersAreNotComparedByDefault() {
        XCTAssertTrue(matches(
            live: liveRequest(url: transfersURL, headers: ["Token": "live"]),
            recorded: recordedRequest(url: transfersURL, headers: ["Token": "recorded"])
        ))
    }

    func testComparedHeaderMustHaveTheSameValue() {
        let configuration = ReplayMatchingConfiguration(comparedHeaderNames: ["Accept-Language"])

        XCTAssertFalse(matches(
            live: liveRequest(url: transfersURL, headers: ["Accept-Language": "fr"]),
            recorded: recordedRequest(url: transfersURL, headers: ["Accept-Language": "en"]),
            configuration: configuration
        ))
    }

    func testComparedHeaderNameIsCaseInsensitive() {
        let configuration = ReplayMatchingConfiguration(comparedHeaderNames: ["Accept-Language"])

        XCTAssertTrue(matches(
            live: liveRequest(url: transfersURL, headers: ["accept-language": "fr"]),
            recorded: recordedRequest(url: transfersURL, headers: ["ACCEPT-LANGUAGE": "fr"]),
            configuration: configuration
        ))
    }

    func testJSONBodyKeyOrderAndFormattingAreIrrelevant() {
        XCTAssertTrue(matches(
            live: liveRequest(url: transfersURL, jsonBody: #"{"amount":240,"beneficiaryId":"b_1029"}"#),
            recorded: recordedRequest(url: transfersURL, body: #"{ "beneficiaryId": "b_1029", "amount": 240 }"#)
        ))
    }

    func testDifferentJSONBodyDoesNotMatch() {
        XCTAssertFalse(matches(
            live: liveRequest(url: transfersURL, jsonBody: #"{"amount":240}"#),
            recorded: recordedRequest(url: transfersURL, body: #"{"amount":500}"#)
        ))
    }

    func testMissingLiveBodyDoesNotMatchRecordedBody() {
        XCTAssertFalse(matches(
            live: liveRequest(url: transfersURL),
            recorded: recordedRequest(url: transfersURL, body: #"{"amount":500}"#)
        ))
    }

    func testIgnoredBodyFieldNameIsRemovedAtEveryDepth() {
        let configuration = ReplayMatchingConfiguration(ignoredBodyFieldNames: ["nonce"])

        XCTAssertTrue(matches(
            live: liveRequest(url: transfersURL, jsonBody: #"{"nonce":"a","items":[{"id":1,"nonce":"b"}]}"#),
            recorded: recordedRequest(url: transfersURL, body: #"{"nonce":"c","items":[{"id":1,"nonce":"d"}]}"#),
            configuration: configuration
        ))
    }

    func testIgnoredBodyFieldPathOnlyAppliesToThatPath() {
        let configuration = ReplayMatchingConfiguration(ignoredBodyFieldPaths: ["meta.timestamp"])

        XCTAssertTrue(matches(
            live: liveRequest(url: transfersURL, jsonBody: #"{"meta":{"timestamp":1},"timestamp":7}"#),
            recorded: recordedRequest(url: transfersURL, body: #"{"meta":{"timestamp":2},"timestamp":7}"#),
            configuration: configuration
        ))
        XCTAssertFalse(matches(
            live: liveRequest(url: transfersURL, jsonBody: #"{"meta":{"timestamp":1},"timestamp":7}"#),
            recorded: recordedRequest(url: transfersURL, body: #"{"meta":{"timestamp":1},"timestamp":8}"#),
            configuration: configuration
        ))
    }

    func testIgnoredBodyFieldPathCrossesArrays() {
        let configuration = ReplayMatchingConfiguration(ignoredBodyFieldPaths: ["items.requestId"])

        XCTAssertTrue(matches(
            live: liveRequest(url: transfersURL, jsonBody: #"{"items":[{"id":1,"requestId":"a"}]}"#),
            recorded: recordedRequest(url: transfersURL, body: #"{"items":[{"id":1,"requestId":"b"}]}"#),
            configuration: configuration
        ))
    }

    func testBodyThatWasNotStoredIsNotCompared() {
        let recordedBody = NetworkContentType.unsupportedBodyPlaceholder(forContentType: "application/x-www-form-urlencoded")
        var live = liveRequest(url: transfersURL, headers: ["Content-Type": "application/x-www-form-urlencoded"])
        live.httpBody = Data("grant_type=password".utf8)

        XCTAssertTrue(matches(live: live, recorded: recordedRequest(url: transfersURL, body: recordedBody)))
    }

    func testBase64EncodedRecordedJSONBodyIsDecoded() {
        let recordedBody = Data(#"{"amount":240}"#.utf8).base64EncodedString()

        XCTAssertTrue(matches(
            live: liveRequest(url: transfersURL, jsonBody: #"{"amount":240}"#),
            recorded: recordedRequest(url: transfersURL, body: recordedBody)
        ))
    }

    private func matches(
        live: URLRequest,
        recorded: RequestDetails,
        configuration: ReplayMatchingConfiguration = ReplayMatchingConfiguration()
    ) -> Bool {
        let builder = ReplayRequestFingerprintBuilder(configuration: configuration)
        let liveFingerprint = builder.fingerprint(
            ofLiveRequest: live,
            queryItems: live.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems
        )
        let recordedFingerprint = builder.fingerprint(
            ofRecordedRequest: recorded,
            queryItems: URLComponents(string: recorded.url)?.queryItems
        )
        return recordedFingerprint.matches(liveFingerprint)
    }

    private func liveRequest(url: String, headers: [String: String] = [:], jsonBody: String? = nil) -> URLRequest {
        ReplayTestFixtures.liveRequest(url: url, headers: headers, jsonBody: jsonBody)
    }

    private func recordedRequest(url: String, headers: [String: String]? = nil, body: String? = nil) -> RequestDetails {
        RequestDetails(url: url, method: "POST", headers: headers, bodyBase64: body, bodySizeBytes: body?.utf8.count ?? 0)
    }
}
