import XCTest
@testable import DiagnosticSDK

final class TraceSessionListFilteringTests: XCTestCase {

    func testPlainSearchMatchesURLAndMethodIgnoringCase() {
        let query = TraceSearchQuery(searchText: "  USERS ")

        XCTAssertEqual(query.scope, .urlOrMethod)
        XCTAssertTrue(query.matches(Self.interaction(url: "https://api.example.com/users"), payload: { nil }))
        XCTAssertFalse(query.matches(Self.interaction(url: "https://api.example.com/feed"), payload: { nil }))
    }

    func testBodyPrefixSearchesRequestAndResponseBodies() {
        let query = TraceSearchQuery(searchText: "Body: Token")
        let payload = Self.payload(requestBody: #"{"token":"abc"}"#, responseHeaders: [:])

        XCTAssertEqual(query.scope, .body)
        XCTAssertEqual(query.term, "Token")
        XCTAssertTrue(query.matches(Self.interaction(url: "https://api.example.com/login"), payload: { payload }))
        XCTAssertFalse(TraceSearchQuery(searchText: "body:secret").matches(Self.interaction(url: "https://x.com"), payload: { payload }))
    }

    func testHeaderPrefixSearchesHeaderNamesAndValues() {
        let payload = Self.payload(requestBody: nil, responseHeaders: ["X-Request-Id": "42"])

        XCTAssertTrue(TraceSearchQuery(searchText: "header:x-request").matches(Self.interaction(url: "https://x.com"), payload: { payload }))
        XCTAssertTrue(TraceSearchQuery(searchText: "header:42").matches(Self.interaction(url: "https://x.com"), payload: { payload }))
        XCTAssertFalse(TraceSearchQuery(searchText: "header:42").matches(Self.interaction(url: "https://x.com"), payload: { nil }))
    }

    func testPrefixWithoutTermMatchesEverything() {
        XCTAssertTrue(TraceSearchQuery(searchText: "body:").matches(Self.interaction(url: "https://x.com"), payload: { nil }))
    }

    func testFiltersCountActiveCriteriaAndMatchHost() {
        let filters = TraceListFilters(status: .client4xx, method: .all, host: "api.example.com")

        XCTAssertEqual(filters.activeFilterCount, 2)
        XCTAssertTrue(filters.matches(Self.interaction(url: "https://api.example.com/a", status: 404)))
        XCTAssertFalse(filters.matches(Self.interaction(url: "https://cdn.example.com/a", status: 404)))
        XCTAssertFalse(filters.matches(Self.interaction(url: "https://api.example.com/a", status: 200)))
    }

    func testFilteringResultListsSortedHostsAndNewestScreenFirst() {
        let snapshot = Self.snapshot(screens: [
            ("Login", [Self.interaction(url: "https://b.example.com/x")]),
            ("Home", [Self.interaction(url: "https://a.example.com/y")])
        ])

        let result = TraceSessionListFiltering.filteringResult(of: snapshot, searchText: "", filters: TraceListFilters(), interactionPayload: { _ in nil })

        XCTAssertEqual(result.availableHosts, ["a.example.com", "b.example.com"])
        XCTAssertEqual(result.matchingScreens.map(\.name), ["Home", "Login"])
    }

    func testDurationSeverityThresholdsAndFormatting() {
        XCTAssertEqual(TraceDurationSeverity(durationMs: 999), .regular)
        XCTAssertEqual(TraceDurationSeverity(durationMs: 1_000), .slow)
        XCTAssertEqual(TraceDurationSeverity(durationMs: 3_000), .verySlow)
        XCTAssertEqual(TraceDurationFormatting.formattedDuration(340), "340 ms")
        XCTAssertEqual(TraceDurationFormatting.formattedDuration(1_840), "1.8 s")
    }

    func testSnapshotKeepsOnlyInteractionsStartedFromCutoff() {
        let cutoff = Date(timeIntervalSince1970: 100)
        let snapshot = Self.snapshot(screens: [
            ("Old", [Self.interaction(url: "https://x.com/old", startedAt: Date(timeIntervalSince1970: 50))]),
            ("Mixed", [
                Self.interaction(url: "https://x.com/before", startedAt: Date(timeIntervalSince1970: 90)),
                Self.interaction(url: "https://x.com/after", startedAt: Date(timeIntervalSince1970: 100))
            ])
        ])

        let keptSnapshot = snapshot.keepingInteractions(startedFrom: cutoff)

        XCTAssertEqual(keptSnapshot.screens.map(\.name), ["Mixed"])
        XCTAssertEqual(keptSnapshot.screens.first?.interactions.map(\.url), ["https://x.com/after"])
    }

    func testStoreClearsOnlyInteractionsStartedBeforeCutoff() {
        let store = DiagnosticSessionStore()
        store.save(event: Self.event(captureId: "old", timestamp: Date(timeIntervalSince1970: 10)))
        store.save(event: Self.event(captureId: "new", timestamp: Date(timeIntervalSince1970: 30)))

        store.clearCurrentSessionContent(startedBefore: Date(timeIntervalSince1970: 20))
        store.save(event: Self.event(captureId: "later", timestamp: Date(timeIntervalSince1970: 40)))

        XCTAssertNil(store.getInteraction(byId: "old"))
        XCTAssertEqual(store.getInteraction(byId: "new")?.request.url, "https://example.com/new")
        XCTAssertEqual(store.getInteraction(byId: "later")?.request.url, "https://example.com/later")
        XCTAssertEqual(store.makeSnapshot().screens.flatMap(\.interactions).map(\.id), ["new", "later"])
    }

    private static func interaction(
        url: String,
        status: Int? = 200,
        startedAt: Date = Date(timeIntervalSince1970: 0)
    ) -> DiagnosticSessionSnapshot.Interaction {
        DiagnosticSessionSnapshot.Interaction(
            id: UUID().uuidString,
            startedAt: startedAt,
            durationMs: 120,
            method: "GET",
            url: url,
            status: status,
            responseBodySizeBytes: nil,
            isMocked: false,
            responseAvailability: .received
        )
    }

    private static func snapshot(screens: [(String, [DiagnosticSessionSnapshot.Interaction])]) -> DiagnosticSessionSnapshot {
        DiagnosticSessionSnapshot(
            sessionId: "session",
            startedAt: Date(timeIntervalSince1970: 0),
            metadata: DiagnosticSessionSnapshot.Metadata(appVersion: "1", appBuild: "1", bundleIdentifier: "x", osVersion: "17", deviceModel: "x", deviceName: "x"),
            screens: screens.map { name, interactions in
                DiagnosticSessionSnapshot.Screen(id: name, name: name, enteredAt: Date(timeIntervalSince1970: 0), exitedAt: nil, interactions: interactions)
            }
        )
    }

    private static func payload(requestBody: String?, responseHeaders: [String: String]) -> NetworkInteraction {
        var payload = NetworkInteraction(
            request: RequestDetails(
                url: "https://x.com",
                method: "POST",
                headers: ["Content-Type": "application/json"],
                bodyBase64: requestBody,
                bodySizeBytes: requestBody?.utf8.count ?? 0,
                bodyEncoding: .text
            )
        )
        payload.response = ResponseDetails(status: 200, headers: responseHeaders, bodyBase64: nil, bodySizeBytes: 0, errorDescription: nil)
        return payload
    }

    private static func event(captureId: String, timestamp: Date) -> NetworkEvent {
        NetworkEvent(
            request: RequestModel(url: "https://example.com/\(captureId)", method: "GET", headers: [:], body: nil),
            response: ResponseModel(
                statusCode: 200,
                headers: [:],
                bodyBase64: nil,
                bodySizeBytes: 0,
                errorDescription: nil,
                bodyEncoding: nil
            ),
            timestamp: timestamp,
            captureId: captureId
        )
    }
}
