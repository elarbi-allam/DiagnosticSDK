import XCTest
@testable import DiagnosticSDK

#if canImport(DiagnosticSDKObjC)
import DiagnosticSDKObjC
#endif

final class ReplayURLProtocolTests: XCTestCase {

    private static let recordedResponseBody = #"{"source":"replay"}"#

    private var wasRuntimeRunning = false
    private var previousReplayState = ReplayNetworkingState.inactive

    override func setUp() {
        super.setUp()
        DiagnosticSDKNetworkHooks.installHooks()
        wasRuntimeRunning = DiagnosticRuntimeState.isRunning.exchange(with: true)
        previousReplayState = ReplayStateMirror.current.value
        ReplayServeJournal.shared.reset()
    }

    override func tearDown() {
        DiagnosticRuntimeState.isRunning.update(wasRuntimeRunning)
        ReplayStateMirror.current.update(previousReplayState)
        ReplayServeJournal.shared.reset()
        super.tearDown()
    }

    func testMatchingRequestIsServedFromTheRecordingAndJournaled() throws {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/feed?page=1&ts=100")
        var rules = ReplayMatchingRules(comparedSections: [.query], ignoredFields: [])
        rules.ignoredFields.insert(ReplayIgnoredField(section: .query, fieldPattern: "ts", scope: .everywhere))
        activateReplay(of: [recorded], rules: rules)

        let (data, response) = try load(URLRequest(url: URL(string: "https://api.example.com/feed?page=1&ts=999")!))

        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(data, Data(Self.recordedResponseBody.utf8))
        XCTAssertEqual(ReplayServeJournal.shared.servedCountsByInteractionID, [recorded.id: 1])
    }

    func testRequestWithBlockingDifferenceIsLeftToTheNetwork() {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/feed?page=1")
        activateReplay(of: [recorded], rules: ReplayMatchingRules(comparedSections: [.query], ignoredFields: []))

        XCTAssertFalse(ReplayURLProtocol.canInit(with: URLRequest(url: URL(string: "https://api.example.com/feed?page=2")!)))
        XCTAssertTrue(ReplayURLProtocol.canInit(with: URLRequest(url: URL(string: "https://api.example.com/feed?page=1")!)))
    }

    func testUploadTaskBodyTakesPartInTheMatching() throws {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/cart", method: "POST", requestBody: #"{"sku":"A1"}"#)
        activateReplay(of: [recorded], rules: ReplayMatchingRules(comparedSections: [.body], ignoredFields: []))
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: URL(string: "https://api.example.com/cart")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let matchingTask = session.uploadTask(with: request, from: Data(#"{"sku":"A1"}"#.utf8))
        let differingTask = session.uploadTask(with: request, from: Data(#"{"sku":"B2"}"#.utf8))

        XCTAssertTrue(ReplayURLProtocol.canInit(with: matchingTask))
        XCTAssertFalse(ReplayURLProtocol.canInit(with: differingTask))
    }

    func testDataTaskBodyTakesPartInTheMatching() throws {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/cart", method: "POST", requestBody: #"{"sku":"A1"}"#)
        activateReplay(of: [recorded], rules: ReplayMatchingRules(comparedSections: [.body], ignoredFields: []))

        let (matchingData, _) = try load(makeJSONPostRequest(url: "https://api.example.com/cart", body: #"{"sku":"A1"}"#))
        XCTAssertEqual(matchingData, Data(Self.recordedResponseBody.utf8))

        let differingResult = loadResult(makeJSONPostRequest(url: "https://api.example.com/cart", body: #"{"sku":"B2"}"#))
        XCTAssertNotEqual(try? differingResult.get().0, Data(Self.recordedResponseBody.utf8))
        XCTAssertEqual(ReplayServeJournal.shared.servedCountsByInteractionID, [recorded.id: 1])
    }

    func testSessionLevelHeadersDoNotBlockTheMatch() {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/login/mobile")
        activateReplay(of: [recorded], rules: ReplayMatchingRules(comparedSections: [.headers], ignoredFields: []))
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpAdditionalHeaders = ["Accept-Language": "fr", "User-Agent": "HostApp"]
        configuration.protocolClasses = [ReplayURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        let task = session.dataTask(with: URLRequest(url: URL(string: "https://api.example.com/login/mobile")!))

        XCTAssertTrue(ReplayURLProtocol.canInit(with: task))
    }

    func testRecordedNetworkFailureIsReplayedAsTheSameError() {
        var recorded = makeRecordedInteraction(url: "https://api.example.com/payment")
        recorded.durationMs = 20
        recorded.response = ResponseDetails(
            status: 0,
            headers: nil,
            bodyBase64: nil,
            bodySizeBytes: 0,
            errorDescription: "The request timed out.",
            networkError: CapturedNetworkError(domain: NSURLErrorDomain, code: URLError.timedOut.rawValue)
        )
        activateReplay(of: [recorded], rules: ReplayMatchingRules(comparedSections: [], ignoredFields: []))

        let result = loadResult(URLRequest(url: URL(string: "https://api.example.com/payment")!))

        guard case .failure(let error as URLError) = result else { return XCTFail("Expected the recorded network error") }
        XCTAssertEqual(error.code, .timedOut)
        XCTAssertEqual(ReplayServeJournal.shared.servedCountsByInteractionID, [recorded.id: 1])
    }

    func testReplayedResponseCarriesTheRecordedFinalURL() throws {
        var recorded = makeRecordedInteraction(url: "https://auth.example.com/authorize")
        recorded.response = ResponseDetails(
            status: 200,
            headers: ["Content-Type": "application/json"],
            bodyBase64: Self.recordedResponseBody,
            bodySizeBytes: Self.recordedResponseBody.utf8.count,
            errorDescription: nil,
            bodyEncoding: .text,
            finalURL: "https://app.example.com/callback?code=42"
        )
        activateReplay(of: [recorded], rules: ReplayMatchingRules(comparedSections: [], ignoredFields: []))

        let (_, response) = try load(URLRequest(url: URL(string: "https://auth.example.com/authorize")!))

        XCTAssertEqual(response.url?.absoluteString, "https://app.example.com/callback?code=42")
    }

    func testModifiedResponseIsServedInsteadOfTheRecording() throws {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/profile")
        var trace = SessionTrace()
        let screen = ScreenNode(name: "Profile")
        screen.networkInteractions = [recorded]
        trace.screens = [screen]
        trace = trace.settingResponseOverride(
            ReplayResponseOverride(status: 503, headers: ["Content-Type": "application/json"], body: #"{"isPremium":true}"#),
            forInteractionID: recorded.id
        )
        ReplayStateMirror.current.update(ReplayNetworkingState(
            isReplayActive: true,
            activeTrace: trace.applyingResponseOverrides(),
            disabledInteractionIDs: [],
            matchingRules: ReplayMatchingRules(comparedSections: [], ignoredFields: [])
        ))

        let (data, response) = try load(URLRequest(url: URL(string: "https://api.example.com/profile")!))

        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 503)
        XCTAssertEqual(data, Data(#"{"isPremium":true}"#.utf8))
    }

    func testRequestOnAnEndpointWithoutRecordingIsNeverClaimed() {
        let recorded = makeRecordedInteraction(url: "https://api.example.com/feed")
        activateReplay(of: [recorded], rules: ReplayMatchingRules(comparedSections: [.body], ignoredFields: []))

        XCTAssertFalse(ReplayURLProtocol.canInit(with: makeJSONPostRequest(url: "https://api.example.com/upload", body: #"{"photo":"..."}"#)))
    }

    private func makeJSONPostRequest(url: String, body: String) -> URLRequest {
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(body.utf8)
        return request
    }

    private func activateReplay(of recordings: [NetworkInteraction], rules: ReplayMatchingRules) {
        var trace = SessionTrace()
        let screen = ScreenNode(name: "Home")
        screen.networkInteractions = recordings
        trace.screens = [screen]
        ReplayStateMirror.current.update(ReplayNetworkingState(
            isReplayActive: true,
            activeTrace: trace,
            disabledInteractionIDs: [],
            matchingRules: rules
        ))
    }

    private func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ReplayURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    private func load(_ request: URLRequest) throws -> (Data, URLResponse) {
        try loadResult(request).get()
    }

    private func loadResult(_ request: URLRequest) -> Result<(Data, URLResponse), Error> {
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let completion = expectation(description: "Replayed response delivered")
        var result: Result<(Data, URLResponse), Error>?
        session.dataTask(with: request) { data, response, error in
            if let data, let response {
                result = .success((data, response))
            } else {
                result = .failure(error ?? URLError(.unknown))
            }
            completion.fulfill()
        }.resume()
        wait(for: [completion], timeout: 5)
        return result ?? .failure(URLError(.timedOut))
    }

    private func makeRecordedInteraction(url: String, method: String = "GET", requestBody: String? = nil) -> NetworkInteraction {
        var interaction = NetworkInteraction(
            request: RequestDetails(
                url: url,
                method: method,
                headers: requestBody == nil ? [:] : ["Content-Type": "application/json"],
                bodyBase64: requestBody,
                bodySizeBytes: requestBody?.utf8.count ?? 0,
                bodyEncoding: requestBody == nil ? nil : .text
            )
        )
        interaction.response = ResponseDetails(
            status: 200,
            headers: ["Content-Type": "application/json"],
            bodyBase64: Self.recordedResponseBody,
            bodySizeBytes: Self.recordedResponseBody.utf8.count,
            errorDescription: nil,
            bodyEncoding: .text
        )
        return interaction
    }
}
