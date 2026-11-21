import XCTest
@testable import DiagnosticSDK

final class ReplayRequestDescriptionTests: XCTestCase {

    func testJSONBodyIsFlattenedIntoTypedFieldPaths() {
        let description = liveDescription(
            body: #"{"user":{"id":7,"active":true,"tags":["a","b"],"meta":{}},"note":null}"#,
            contentType: "application/json"
        )

        XCTAssertEqual(description.bodyFields, [
            "user.id": "7",
            "user.active": "true",
            "user.tags[0]": "a",
            "user.tags[1]": "b",
            "user.meta": "{}",
            "note": "null"
        ])
    }

    func testFormBodyIsSplitIntoFields() {
        let description = liveDescription(body: "grant_type=password&scope=read", contentType: "application/x-www-form-urlencoded")

        XCTAssertEqual(description.bodyFields, ["grant_type": "password", "scope": "read"])
    }

    func testTextualBodyIsComparedAsAWhole() {
        let description = liveDescription(body: "<order id=\"1\"/>", contentType: "application/xml")

        XCTAssertEqual(description.bodyFields, [ReplayRequestDescription.wholeBodyFieldKey: "<order id=\"1\"/>"])
    }

    func testBinaryBodyCannotBeCompared() {
        let description = liveDescription(body: "--boundary\r\n", contentType: "multipart/form-data; boundary=boundary")

        XCTAssertNil(description.bodyFields)
    }

    func testTruncatedRecordedBodyCannotBeCompared() {
        let request = RequestDetails(
            url: "https://api.example.com/cart",
            method: "post",
            headers: ["Content-Type": "application/json"],
            bodyBase64: #"{"items":"#,
            bodySizeBytes: 9_000_000,
            bodyEncoding: .text,
            isBodyTruncated: true
        )

        let description = ReplayRequestDescription(recordedRequest: request)

        XCTAssertEqual(description?.endpoint, ReplayEndpoint(method: "POST", path: "/cart"))
        XCTAssertNil(description?.bodyFields)
    }

    func testRepeatedQueryParametersAreKeptTogetherAndHeadersAreLowercased() {
        var request = URLRequest(url: URL(string: "https://api.example.com/search?tag=a&tag=b&empty")!)
        request.setValue("fr", forHTTPHeaderField: "Accept-Language")

        let description = ReplayRequestDescription(liveRequest: request)

        XCTAssertEqual(description?.queryFields, ["tag": "a,b", "empty": ""])
        XCTAssertEqual(description?.headerFields["accept-language"], "fr")
        XCTAssertEqual(description?.bodyFields, [:])
    }

    func testFieldPatternGroupsArrayIndexes() {
        XCTAssertEqual(ReplayRequestDescription.fieldPattern(of: "items[12].price"), "items[].price")
    }

    func testMatchingRulesSurviveARoundTripThroughPersistence() throws {
        let suiteName = "ReplayRequestDescriptionTests.\(UUID().uuidString)"
        let userDefaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { userDefaults.removePersistentDomain(forName: suiteName) }
        let persistenceStore = ReplayPersistenceStore(userDefaults: userDefaults)
        var rules = ReplayMatchingRules.default
        rules.setSection(.headers, isCompared: true)
        rules.ignoredFields.insert(ReplayIgnoredField(
            section: .query,
            fieldPattern: "ts",
            scope: .endpoint(ReplayEndpoint(method: "GET", path: "/feed"))
        ))

        XCTAssertEqual(persistenceStore.matchingRules, .default)
        persistenceStore.matchingRules = rules
        persistenceStore.activeTraceFileName = "Dx_session.json"

        XCTAssertEqual(ReplayPersistenceStore(userDefaults: userDefaults).matchingRules, rules)
        XCTAssertEqual(ReplayPersistenceStore(userDefaults: userDefaults).activeTraceFileName, "Dx_session.json")
    }

    private func liveDescription(body: String, contentType: String) -> ReplayRequestDescription {
        var request = URLRequest(url: URL(string: "https://api.example.com/resource")!)
        request.httpMethod = "POST"
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(body.utf8)
        return ReplayRequestDescription(liveRequest: request)!
    }
}
