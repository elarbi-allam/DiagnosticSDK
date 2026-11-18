import XCTest
@testable import DiagnosticSDK

enum ReplayTestFixtures {

    static func interaction(
        id: String,
        method: String = "GET",
        url: String,
        requestBody: String? = nil,
        responseBody: String = "{}",
        responseContentType: String = "application/json"
    ) -> NetworkInteraction {
        var interaction = NetworkInteraction(
            id: id,
            request: RequestDetails(
                url: url,
                method: method,
                headers: requestBody == nil ? nil : ["Content-Type": "application/json"],
                bodyBase64: requestBody,
                bodySizeBytes: requestBody?.utf8.count ?? 0
            ),
            startedAt: Date(timeIntervalSince1970: 0)
        )
        interaction.response = ResponseDetails(
            status: 200,
            headers: ["Content-Type": responseContentType],
            bodyBase64: Data(responseBody.utf8).base64EncodedString(),
            bodySizeBytes: responseBody.utf8.count,
            errorDescription: nil
        )
        return interaction
    }

    static func state(
        replaying interactions: [NetworkInteraction],
        queryMatchingMode: ReplayQueryMatchingMode = .strict,
        matchingConfiguration: ReplayMatchingConfiguration = ReplayMatchingConfiguration(),
        disabledInteractionIDs: Set<String> = [],
        traceActivationID: UUID = UUID()
    ) -> ReplayNetworkingState {
        let screen = ScreenNode(name: "HomeViewController")
        screen.networkInteractions = interactions
        var trace = SessionTrace()
        trace.screens = [screen]

        return ReplayNetworkingState(
            isReplayActive: true,
            activeTrace: trace,
            disabledInteractionIDs: disabledInteractionIDs,
            queryMatchingMode: queryMatchingMode,
            matchingConfiguration: matchingConfiguration,
            traceActivationID: traceActivationID
        )
    }

    static func liveRequest(
        method: String = "GET",
        url: String,
        headers: [String: String] = [:],
        jsonBody: String? = nil
    ) -> URLRequest {
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = method
        headers.forEach { request.setValue($0.value, forHTTPHeaderField: $0.key) }
        if let jsonBody {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(jsonBody.utf8)
        }
        return request
    }
}

final class ReplayMatchEngineTests: XCTestCase {

    private let accountsURL = "https://uat.example.test/v1/accounts"
    private let transfersURL = "https://uat.example.test/v1/transfers"

    func testHostIsIgnored() {
        let state = ReplayTestFixtures.state(replaying: [
            ReplayTestFixtures.interaction(id: "accounts", url: accountsURL)
        ])

        let served = servedID(for: .init(url: "https://api.example.test/v1/accounts"), in: state)

        XCTAssertEqual(served, "accounts")
    }

    func testMethodAndPathMustBeTheSame() {
        let state = ReplayTestFixtures.state(replaying: [
            ReplayTestFixtures.interaction(id: "accounts", url: accountsURL)
        ])
        let engine = ReplayMatchEngine()

        XCTAssertFalse(engine.containsMatch(for: ReplayTestFixtures.liveRequest(method: "POST", url: accountsURL), in: state))
        XCTAssertFalse(engine.containsMatch(for: ReplayTestFixtures.liveRequest(url: transfersURL), in: state))
    }

    func testInteractionWithoutJSONResponseIsNotReplayed() {
        let state = ReplayTestFixtures.state(replaying: [
            ReplayTestFixtures.interaction(id: "page", url: accountsURL, responseContentType: "text/html")
        ])

        XCTAssertNil(servedID(for: .init(url: accountsURL), in: state))
    }

    func testStrictModeServesTheResponseRecordedForTheSameBody() {
        let state = ReplayTestFixtures.state(replaying: [
            ReplayTestFixtures.interaction(id: "small", method: "POST", url: transfersURL, requestBody: #"{"amount":240}"#),
            ReplayTestFixtures.interaction(id: "large", method: "POST", url: transfersURL, requestBody: #"{"amount":900}"#)
        ])

        let served = servedID(for: .init(method: "POST", url: transfersURL, jsonBody: #"{"amount":900}"#), in: state)

        XCTAssertEqual(served, "large")
    }

    func testStrictModeRejectsVolatileBodyFieldUntilItIsIgnored() {
        let recorded = [
            ReplayTestFixtures.interaction(
                id: "transfer",
                method: "POST",
                url: transfersURL,
                requestBody: #"{"amount":240,"nonce":"8f1c"}"#
            )
        ]
        let live = LiveRequest(method: "POST", url: transfersURL, jsonBody: #"{"amount":240,"nonce":"d40b"}"#)

        XCTAssertNil(servedID(for: live, in: ReplayTestFixtures.state(replaying: recorded)))
        XCTAssertEqual(
            servedID(for: live, in: ReplayTestFixtures.state(
                replaying: recorded,
                matchingConfiguration: ReplayMatchingConfiguration(ignoredBodyFieldNames: ["nonce"])
            )),
            "transfer"
        )
    }

    func testStrictModeIgnoresConfiguredQueryParameter() {
        let state = ReplayTestFixtures.state(
            replaying: [ReplayTestFixtures.interaction(id: "accounts", url: accountsURL + "?page=2&key=recorded")],
            matchingConfiguration: ReplayMatchingConfiguration(ignoredQueryParameterNames: ["key"])
        )

        XCTAssertEqual(servedID(for: .init(url: accountsURL + "?key=live&page=2"), in: state), "accounts")
        XCTAssertNil(servedID(for: .init(url: accountsURL + "?key=live&page=3"), in: state))
    }

    func testIgnoreModeOnlyComparesMethodAndPath() {
        let state = ReplayTestFixtures.state(
            replaying: [
                ReplayTestFixtures.interaction(
                    id: "transfer",
                    method: "POST",
                    url: transfersURL + "?page=2",
                    requestBody: #"{"amount":240}"#
                )
            ],
            queryMatchingMode: .ignore
        )

        let served = servedID(for: .init(method: "POST", url: transfersURL + "?page=9", jsonBody: #"{"amount":1}"#), in: state)

        XCTAssertEqual(served, "transfer")
    }

    func testIdenticalRequestsAreServedInRecordedOrderThenKeepTheLastOne() {
        let engine = ReplayMatchEngine()
        let state = ReplayTestFixtures.state(replaying: [
            ReplayTestFixtures.interaction(id: "pending", url: accountsURL),
            ReplayTestFixtures.interaction(id: "done", url: accountsURL)
        ])

        let servedIDs = (1...3).map { _ in servedID(for: .init(url: accountsURL), in: state, using: engine) }

        XCTAssertEqual(servedIDs, ["pending", "done", "done"])
    }

    func testReadAfterReplayedStateChangeServesTheResponseRecordedAfterIt() {
        let engine = ReplayMatchEngine()
        let state = ReplayTestFixtures.state(replaying: [
            ReplayTestFixtures.interaction(id: "balance-1200-home", url: accountsURL),
            ReplayTestFixtures.interaction(id: "balance-1200-transfer", url: accountsURL),
            ReplayTestFixtures.interaction(id: "transfer", method: "POST", url: transfersURL),
            ReplayTestFixtures.interaction(id: "balance-960", url: accountsURL)
        ])

        let servedIDs = [
            servedID(for: .init(url: accountsURL), in: state, using: engine),
            servedID(for: .init(method: "POST", url: transfersURL), in: state, using: engine),
            servedID(for: .init(url: accountsURL), in: state, using: engine)
        ]

        XCTAssertEqual(servedIDs, ["balance-1200-home", "transfer", "balance-960"])
    }

    func testDisabledStateChangeDoesNotHoldBackLaterResponses() {
        let engine = ReplayMatchEngine()
        let state = ReplayTestFixtures.state(
            replaying: [
                ReplayTestFixtures.interaction(id: "balance-1200", url: accountsURL),
                ReplayTestFixtures.interaction(id: "transfer", method: "POST", url: transfersURL),
                ReplayTestFixtures.interaction(id: "balance-960", url: accountsURL)
            ],
            disabledInteractionIDs: ["transfer"]
        )

        let servedIDs = (1...2).map { _ in servedID(for: .init(url: accountsURL), in: state, using: engine) }

        XCTAssertEqual(servedIDs, ["balance-1200", "balance-960"])
    }

    func testDisabledInteractionIsSkipped() {
        let state = ReplayTestFixtures.state(
            replaying: [
                ReplayTestFixtures.interaction(id: "first", url: accountsURL),
                ReplayTestFixtures.interaction(id: "second", url: accountsURL)
            ],
            disabledInteractionIDs: ["first"]
        )

        XCTAssertEqual(servedID(for: .init(url: accountsURL), in: state), "second")
    }

    func testCheckingForAMatchDoesNotConsumeIt() {
        let engine = ReplayMatchEngine()
        let state = ReplayTestFixtures.state(replaying: [
            ReplayTestFixtures.interaction(id: "first", url: accountsURL),
            ReplayTestFixtures.interaction(id: "second", url: accountsURL)
        ])
        let liveRequest = ReplayTestFixtures.liveRequest(url: accountsURL)

        XCTAssertTrue(engine.containsMatch(for: liveRequest, in: state))
        XCTAssertTrue(engine.containsMatch(for: liveRequest, in: state))

        XCTAssertEqual(engine.consumeMatch(for: liveRequest, in: state)?.id, "first")
    }

    func testNewTraceActivationRestartsFromTheFirstOccurrence() {
        let engine = ReplayMatchEngine()
        let interactions = [
            ReplayTestFixtures.interaction(id: "first", url: accountsURL),
            ReplayTestFixtures.interaction(id: "second", url: accountsURL)
        ]
        let firstActivation = ReplayTestFixtures.state(replaying: interactions)
        let secondActivation = ReplayTestFixtures.state(replaying: interactions)

        _ = servedID(for: .init(url: accountsURL), in: firstActivation, using: engine)

        XCTAssertEqual(servedID(for: .init(url: accountsURL), in: secondActivation, using: engine), "first")
    }

    func testClosestMismatchNamesTheFieldsThatDiffer() {
        let state = ReplayTestFixtures.state(replaying: [
            ReplayTestFixtures.interaction(
                id: "other-amount",
                method: "POST",
                url: transfersURL + "?page=1",
                requestBody: #"{"amount":900,"nonce":"8f1c"}"#
            ),
            ReplayTestFixtures.interaction(
                id: "same-amount",
                method: "POST",
                url: transfersURL + "?page=1",
                requestBody: #"{"amount":240,"nonce":"8f1c"}"#
            )
        ])
        let liveRequest = ReplayTestFixtures.liveRequest(
            method: "POST",
            url: transfersURL + "?page=1",
            jsonBody: #"{"amount":240,"nonce":"d40b"}"#
        )

        let mismatch = ReplayMatchEngine().closestMismatch(for: liveRequest, in: state)

        XCTAssertEqual(mismatch, ReplayMismatch(
            route: ReplayRoute(method: "POST", path: "/v1/transfers"),
            closestInteractionID: "same-amount",
            differences: [.bodyField("nonce")]
        ))
    }

    func testRequestOnUnrecordedRouteHasNoClosestMismatch() {
        let state = ReplayTestFixtures.state(replaying: [
            ReplayTestFixtures.interaction(id: "accounts", url: accountsURL)
        ])

        XCTAssertNil(ReplayMatchEngine().closestMismatch(for: ReplayTestFixtures.liveRequest(url: transfersURL), in: state))
    }

    func testStateWithoutTraceNeverMatches() {
        XCTAssertFalse(ReplayMatchEngine().containsMatch(
            for: ReplayTestFixtures.liveRequest(url: accountsURL),
            in: ReplayNetworkingState.inactive
        ))
    }

    private struct LiveRequest {
        var method = "GET"
        let url: String
        var jsonBody: String?
    }

    private func servedID(
        for liveRequest: LiveRequest,
        in state: ReplayNetworkingState,
        using engine: ReplayMatchEngine = ReplayMatchEngine()
    ) -> String? {
        engine.consumeMatch(
            for: ReplayTestFixtures.liveRequest(method: liveRequest.method, url: liveRequest.url, jsonBody: liveRequest.jsonBody),
            in: state
        )?.id
    }
}
