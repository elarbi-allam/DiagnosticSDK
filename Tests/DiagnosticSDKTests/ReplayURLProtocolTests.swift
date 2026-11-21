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
        return try XCTUnwrap(result).get()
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
