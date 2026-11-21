import XCTest
@testable import DiagnosticSDK

final class ReplayMatchEngineTests: XCTestCase {

    private let pathOnlyRules = ReplayMatchingRules(comparedSections: [], ignoredFields: [])
    private let queryRules = ReplayMatchingRules(comparedSections: [.query], ignoredFields: [])

    func testPathOnlyRulesServeRecordingWhateverTheQuery() {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/feed?page=1&ts=100")

        let match = findMatch(for: liveRequest("https://api.example.com/feed?page=9"), recordings: [recorded], rules: pathOnlyRules)

        XCTAssertEqual(match?.id, recorded.id)
    }

    func testDifferentMethodNeverMatches() {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/feed", method: "POST")

        XCTAssertNil(findMatch(for: liveRequest("https://api.example.com/feed"), recordings: [recorded], rules: pathOnlyRules))
    }

    func testDifferingQueryParameterBlocksUntilItIsIgnored() {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/feed?page=1&ts=100")
        let live = liveRequest("https://api.example.com/feed?page=1&ts=200")

        XCTAssertNil(findMatch(for: live, recordings: [recorded], rules: queryRules))

        var rules = queryRules
        rules.ignoredFields.insert(ReplayIgnoredField(section: .query, fieldPattern: "ts", scope: .everywhere))
        XCTAssertEqual(findMatch(for: live, recordings: [recorded], rules: rules)?.id, recorded.id)
    }

    func testEndpointScopedRuleOnlyAppliesToItsEndpoint() {
        let feed = makeRecordedInteraction(url: "https://api.example.com/feed?ts=1")
        let orders = makeRecordedInteraction(url: "https://api.example.com/orders?ts=1")
        var rules = queryRules
        rules.ignoredFields.insert(ReplayIgnoredField(
            section: .query,
            fieldPattern: "ts",
            scope: .endpoint(ReplayEndpoint(method: "GET", path: "/feed"))
        ))

        XCTAssertEqual(findMatch(for: liveRequest("https://api.example.com/feed?ts=2"), recordings: [feed, orders], rules: rules)?.id, feed.id)
        XCTAssertNil(findMatch(for: liveRequest("https://api.example.com/orders?ts=2"), recordings: [feed, orders], rules: rules))
    }

    func testJSONBodyIsComparedFieldByFieldAndIgnoredByPattern() {
        let recorded = makeRecordedInteraction(
            url: "https://api.example.com/cart",
            method: "POST",
            requestBody: #"{"items":[{"id":1,"addedAt":"10:00"},{"id":2,"addedAt":"10:01"}]}"#
        )
        let live = liveRequest(
            "https://api.example.com/cart",
            method: "POST",
            body: #"{"items":[{"addedAt":"11:00","id":1},{"addedAt":"11:05","id":2}]}"#
        )
        var rules = ReplayMatchingRules(comparedSections: [.body], ignoredFields: [])

        let differences = comparisons(for: live, recordings: [recorded], rules: rules).first?.sections
            .first { $0.section == .body }?
            .blockingDifferences
            .map(\.fieldKey)
        XCTAssertEqual(differences, ["items[0].addedAt", "items[1].addedAt"])

        rules.ignoredFields.insert(ReplayIgnoredField(section: .body, fieldPattern: "items[].addedAt", scope: .everywhere))
        XCTAssertEqual(findMatch(for: live, recordings: [recorded], rules: rules)?.id, recorded.id)
    }

    func testHeadersAreComparedCaseInsensitivelyAndDefaultRulesIgnoreAuthorization() {
        let recorded = makeRecordedInteraction(
            url: "https://api.example.com/me",
            requestHeaders: ["Authorization": "Bearer old", "X-Locale": "fr"]
        )
        var rules = ReplayMatchingRules.default
        rules.setSection(.headers, isCompared: true)

        let sameLocale = liveRequest("https://api.example.com/me", headers: ["authorization": "Bearer new", "x-locale": "fr"])
        let otherLocale = liveRequest("https://api.example.com/me", headers: ["authorization": "Bearer new", "x-locale": "en"])

        XCTAssertEqual(findMatch(for: sameLocale, recordings: [recorded], rules: rules)?.id, recorded.id)
        XCTAssertNil(findMatch(for: otherLocale, recordings: [recorded], rules: rules))
    }

    func testUnobservableRecordedBodyNeverBlocksMatching() {
        let recorded = makeRecordedInteraction(
            url: "https://api.example.com/upload",
            method: "POST",
            requestBodyOmission: .notObservableForTaskType
        )
        let live = liveRequest("https://api.example.com/upload", method: "POST", body: #"{"name":"photo"}"#)
        let rules = ReplayMatchingRules(comparedSections: [.body], ignoredFields: [])

        XCTAssertEqual(findMatch(for: live, recordings: [recorded], rules: rules)?.id, recorded.id)
    }

    func testRepeatedRequestsAreServedInRecordedOrderThenStayOnTheLastRecording() {
        let first = makeRecordedInteraction(url: "https://api.example.com/feed", startedAt: Date(timeIntervalSince1970: 1))
        let second = makeRecordedInteraction(url: "https://api.example.com/feed", startedAt: Date(timeIntervalSince1970: 2))
        let live = liveRequest("https://api.example.com/feed")

        XCTAssertEqual(findMatch(for: live, recordings: [second, first], rules: pathOnlyRules, servedCounts: [:])?.id, first.id)
        XCTAssertEqual(findMatch(for: live, recordings: [second, first], rules: pathOnlyRules, servedCounts: [first.id: 1])?.id, second.id)
        XCTAssertEqual(
            findMatch(for: live, recordings: [second, first], rules: pathOnlyRules, servedCounts: [first.id: 1, second.id: 1])?.id,
            second.id
        )
    }

    func testDisabledRecordingsAreNeitherServedNorCompared() {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/feed")
        let state = makeState(recordings: [recorded], rules: pathOnlyRules, disabledInteractionIDs: [recorded.id])
        let live = ReplayRequestDescription(liveRequest: liveRequest("https://api.example.com/feed"))!

        XCTAssertNil(ReplayMatchEngine().findMatch(for: live, in: state, servedCountsByInteractionID: [:]))
        XCTAssertTrue(ReplayMatchEngine().comparisons(for: live, in: state).isEmpty)
    }

    func testComparisonsListClosestRecordingFirst() {
        let far = makeRecordedInteraction(url: "https://api.example.com/feed?page=2&sort=new", startedAt: Date(timeIntervalSince1970: 1))
        let close = makeRecordedInteraction(url: "https://api.example.com/feed?page=1&sort=new", startedAt: Date(timeIntervalSince1970: 2))

        let result = comparisons(for: liveRequest("https://api.example.com/feed?page=1&sort=old"), recordings: [far, close], rules: queryRules)

        XCTAssertEqual(result.map(\.recordedInteraction.id), [close.id, far.id])
        XCTAssertEqual(result.map(\.blockingDifferenceCount), [1, 2])
    }

    func testDiagnosisClassifiesEveryLiveRequest() {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/feed?ts=1")
        var rules = queryRules
        let state = makeState(recordings: [recorded], rules: rules)
        let replayed = makeRecordedInteraction(url: "https://api.example.com/feed?ts=1")
        let missed = makeRecordedInteraction(url: "https://api.example.com/feed?ts=2")
        let network = makeRecordedInteraction(url: "https://api.example.com/ads")
        let liveRequests = [
            ReplayLiveRequest(interaction: replayed, wasReplayed: true),
            ReplayLiveRequest(interaction: missed, wasReplayed: false),
            ReplayLiveRequest(interaction: network, wasReplayed: false)
        ]
        let diagnoser = ReplayLiveSessionDiagnoser(matchEngine: ReplayMatchEngine())

        let diagnosis = diagnoser.diagnose(liveRequests, in: state)

        XCTAssertEqual(diagnosis.sourcesByLiveInteractionID[replayed.id], .replayed)
        XCTAssertEqual(diagnosis.sourcesByLiveInteractionID[missed.id], .missed)
        XCTAssertEqual(diagnosis.sourcesByLiveInteractionID[network.id], .network)
        XCTAssertEqual(diagnosis.latestMissedLiveInteractionIDByRecordedID[recorded.id], missed.id)

        rules.ignoredFields.insert(ReplayIgnoredField(section: .query, fieldPattern: "ts", scope: .everywhere))
        let resolvedDiagnosis = diagnoser.diagnose(liveRequests, in: makeState(recordings: [recorded], rules: rules))
        XCTAssertEqual(resolvedDiagnosis.sourcesByLiveInteractionID[missed.id], .resolved)
    }

    func testDiagnosisIsEmptyWhileReplayIsInactive() {
        let interaction = makeRecordedInteraction(url: "https://api.example.com/feed")

        let diagnosis = ReplayLiveSessionDiagnoser().diagnose(
            [ReplayLiveRequest(interaction: interaction, wasReplayed: false)],
            in: .inactive
        )

        XCTAssertEqual(diagnosis, .empty)
    }

    private func findMatch(
        for request: URLRequest,
        recordings: [NetworkInteraction],
        rules: ReplayMatchingRules,
        servedCounts: [String: Int] = [:]
    ) -> NetworkInteraction? {
        ReplayMatchEngine().findMatch(
            for: ReplayRequestDescription(liveRequest: request)!,
            in: makeState(recordings: recordings, rules: rules),
            servedCountsByInteractionID: servedCounts
        )
    }

    private func comparisons(
        for request: URLRequest,
        recordings: [NetworkInteraction],
        rules: ReplayMatchingRules
    ) -> [ReplayCandidateComparison] {
        ReplayMatchEngine().comparisons(
            for: ReplayRequestDescription(liveRequest: request)!,
            in: makeState(recordings: recordings, rules: rules)
        )
    }

    private func makeState(
        recordings: [NetworkInteraction],
        rules: ReplayMatchingRules,
        disabledInteractionIDs: Set<String> = []
    ) -> ReplayNetworkingState {
        var trace = SessionTrace()
        let screen = ScreenNode(name: "Home")
        screen.networkInteractions = recordings
        trace.screens = [screen]
        return ReplayNetworkingState(
            isReplayActive: true,
            activeTrace: trace,
            disabledInteractionIDs: disabledInteractionIDs,
            matchingRules: rules
        )
    }

    private func liveRequest(
        _ url: String,
        method: String = "GET",
        headers: [String: String] = [:],
        body: String? = nil
    ) -> URLRequest {
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = method
        headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(body.utf8)
        }
        return request
    }

    private func makeRecordedInteraction(
        url: String,
        method: String = "GET",
        requestHeaders: [String: String] = [:],
        requestBody: String? = nil,
        requestBodyOmission: CapturedBodyOmission? = nil,
        startedAt: Date = Date()
    ) -> NetworkInteraction {
        var headers = requestHeaders
        if requestBody != nil {
            headers["Content-Type"] = "application/json"
        }
        var interaction = NetworkInteraction(
            request: RequestDetails(
                url: url,
                method: method,
                headers: headers,
                bodyBase64: requestBody,
                bodySizeBytes: requestBody?.utf8.count ?? (requestBodyOmission == nil ? 0 : 512),
                bodyEncoding: requestBody == nil ? nil : .text,
                bodyOmission: requestBodyOmission
            ),
            startedAt: startedAt
        )
        interaction.response = ResponseDetails(
            status: 200,
            headers: ["Content-Type": "application/json"],
            bodyBase64: "{}",
            bodySizeBytes: 2,
            errorDescription: nil,
            bodyEncoding: .text
        )
        return interaction
    }
}
