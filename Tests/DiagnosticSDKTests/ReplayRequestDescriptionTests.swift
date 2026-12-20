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

    func testFormBodyWithUnescapedCharactersIsDecodedWithoutTrapping() {
        let description = liveDescription(
            body: #"user=ada lovelace&note={"a":1}&rate=100%&city=Saint+Denis&code=%C3%A9"#,
            contentType: "application/x-www-form-urlencoded"
        )

        XCTAssertEqual(description.bodyFields, [
            "user": "ada lovelace",
            "note": #"{"a":1}"#,
            "rate": "100%",
            "city": "Saint Denis",
            "code": "é"
        ])
    }

    func testTextualBodyIsComparedAsAWhole() {
        let description = liveDescription(body: "<order id=\"1\"/>", contentType: "application/xml")

        XCTAssertEqual(description.bodyFields, [ReplayRequestDescription.wholeBodyFieldKey: "<order id=\"1\"/>"])
    }

    func testBinaryBodyCannotBeCompared() {
        let description = liveDescription(body: "--boundary\r\n", contentType: "multipart/form-data; boundary=boundary")

        XCTAssertNil(description.bodyFields)
    }

    func testRecordedBodyOverTheLimitCannotBeCompared() {
        let request = RequestDetails(
            url: "https://api.example.com/cart",
            method: "post",
            headers: ["Content-Type": "application/json"],
            bodyBase64: nil,
            bodySizeBytes: 9_000_000,
            bodyCaptureLimitBytes: 2_097_152,
            bodyOmission: .sizeLimitExceeded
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

    func testFieldPatternKeepsBracketsThatAreNotArrayIndexes() {
        XCTAssertEqual(ReplayRequestDescription.fieldPattern(of: "matrix[0][3]"), "matrix[][]")
        XCTAssertEqual(ReplayRequestDescription.fieldPattern(of: "list[[7]]"), "list[[]]")
        XCTAssertEqual(ReplayRequestDescription.fieldPattern(of: "filter[name]"), "filter[name]")
        XCTAssertEqual(ReplayRequestDescription.fieldPattern(of: "tags[]"), "tags[]")
        XCTAssertEqual(ReplayRequestDescription.fieldPattern(of: "items[12"), "items[12")
    }

    func testMatchingRulesSurviveARoundTripThroughPersistence() throws {
        let suiteName = "ReplayRequestDescriptionTests.\(UUID().uuidString)"
        let userDefaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { userDefaults.removePersistentDomain(forName: suiteName) }
        let persistenceStore = ReplayPersistenceStore(userDefaults: userDefaults)
        var rules = ReplayMatchingRules.default
        rules.setSection(.headers, isCompared: false)
        rules.ignoredFields.insert(ReplayIgnoredField(
            section: .query,
            fieldPattern: "ts",
            scope: .endpoint(ReplayEndpoint(method: "GET", path: "/feed"))
        ))

        XCTAssertEqual(persistenceStore.matchingRules(forTraceFileName: "Dx_session.json"), .default)
        persistenceStore.setMatchingRules(rules, forTraceFileName: "Dx_session.json")
        persistenceStore.activeTraceFileName = "Dx_session.json"

        XCTAssertEqual(ReplayPersistenceStore(userDefaults: userDefaults).matchingRules(forTraceFileName: "Dx_session.json"), rules)
        XCTAssertEqual(ReplayPersistenceStore(userDefaults: userDefaults).matchingRules(forTraceFileName: "Dx_home.json"), .default)
        XCTAssertEqual(ReplayPersistenceStore(userDefaults: userDefaults).activeTraceFileName, "Dx_session.json")
    }

    func testTraceWithoutOwnRulesStartsFromTheSharedRules() throws {
        let suiteName = "ReplayRequestDescriptionTests.\(UUID().uuidString)"
        let userDefaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { userDefaults.removePersistentDomain(forName: suiteName) }
        let persistenceStore = ReplayPersistenceStore(userDefaults: userDefaults)
        var sharedRules = ReplayMatchingRules.default
        sharedRules.servesMatchesInSequence = true

        persistenceStore.setMatchingRules(sharedRules, forTraceFileName: nil)

        XCTAssertEqual(persistenceStore.matchingRules(forTraceFileName: "Dx_checkout.json"), sharedRules)
    }

    func testForgettingATraceFileDropsItsRulesAndDisabledRecordings() throws {
        let suiteName = "ReplayRequestDescriptionTests.\(UUID().uuidString)"
        let userDefaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { userDefaults.removePersistentDomain(forName: suiteName) }
        let persistenceStore = ReplayPersistenceStore(userDefaults: userDefaults)
        var traceRules = ReplayMatchingRules.default
        traceRules.servesMatchesInSequence = true
        persistenceStore.setMatchingRules(traceRules, forTraceFileName: "Dx_checkout.json")
        persistenceStore.setDisabledInteractionIDs(["save-2"], forTraceFileName: "Dx_checkout.json")

        persistenceStore.forgetReplaySettings(ofTraceFileName: "Dx_checkout.json")

        XCTAssertEqual(persistenceStore.matchingRules(forTraceFileName: "Dx_checkout.json"), .default)
        XCTAssertEqual(persistenceStore.disabledInteractionIDs(forTraceFileName: "Dx_checkout.json"), [])
    }

    func testDisabledRecordingsAreRememberedPerTraceFile() throws {
        let suiteName = "ReplayRequestDescriptionTests.\(UUID().uuidString)"
        let userDefaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { userDefaults.removePersistentDomain(forName: suiteName) }
        let persistenceStore = ReplayPersistenceStore(userDefaults: userDefaults)

        persistenceStore.setDisabledInteractionIDs(["save-2"], forTraceFileName: "Dx_checkout.json")
        persistenceStore.setDisabledInteractionIDs(["feed-1"], forTraceFileName: "Dx_home.json")
        persistenceStore.setDisabledInteractionIDs([], forTraceFileName: "Dx_home.json")

        XCTAssertEqual(ReplayPersistenceStore(userDefaults: userDefaults).disabledInteractionIDs(forTraceFileName: "Dx_checkout.json"), ["save-2"])
        XCTAssertEqual(ReplayPersistenceStore(userDefaults: userDefaults).disabledInteractionIDs(forTraceFileName: "Dx_home.json"), [])
    }

    private func liveDescription(body: String, contentType: String) -> ReplayRequestDescription {
        var request = URLRequest(url: URL(string: "https://api.example.com/resource")!)
        request.httpMethod = "POST"
        request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(body.utf8)
        return ReplayRequestDescription(liveRequest: request)!
    }
}
