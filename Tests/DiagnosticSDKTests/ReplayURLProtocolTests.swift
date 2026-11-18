import Combine
import XCTest
@testable import DiagnosticSDK

#if canImport(DiagnosticSDKObjC)
import DiagnosticSDKObjC
#endif

final class ReplayURLProtocolTests: XCTestCase {

    private let transfersURL = "https://replay.example.test/v1/transfers"
    private var session: URLSession!

    override func setUp() {
        super.setUp()
        DiagnosticSDKNetworkHooks.installHooks()

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ReplayURLProtocol.self]
        session = URLSession(configuration: configuration)

        DiagnosticRuntimeState.isRunning.update(true)
        ReplayStateMirror.current.update(ReplayTestFixtures.state(replaying: [
            ReplayTestFixtures.interaction(
                id: "small",
                method: "POST",
                url: transfersURL,
                requestBody: #"{"amount":240}"#,
                responseBody: #"{"served":"small"}"#
            ),
            ReplayTestFixtures.interaction(
                id: "large",
                method: "POST",
                url: transfersURL,
                requestBody: #"{"amount":900}"#,
                responseBody: #"{"served":"large"}"#
            )
        ]))
    }

    override func tearDown() {
        ReplayStateMirror.current.update(.inactive)
        DiagnosticRuntimeState.isRunning.update(false)
        session.invalidateAndCancel()
        session = nil
        super.tearDown()
    }

    func testDataTaskIsReplayedWithTheResponseRecordedForItsBody() {
        let request = ReplayTestFixtures.liveRequest(method: "POST", url: transfersURL, jsonBody: #"{"amount":900}"#)

        let responseBody = replayedResponseBody { completionHandler in
            self.session.dataTask(with: request, completionHandler: completionHandler)
        }

        XCTAssertEqual(responseBody, #"{"served":"large"}"#)
    }

    func testUploadTaskIsReplayedWithTheResponseRecordedForItsUploadedBody() {
        var request = ReplayTestFixtures.liveRequest(method: "POST", url: transfersURL)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let uploadedBody = Data(#"{"amount":240}"#.utf8)

        let responseBody = replayedResponseBody { completionHandler in
            self.session.uploadTask(with: request, from: uploadedBody, completionHandler: completionHandler)
        }

        XCTAssertEqual(responseBody, #"{"served":"small"}"#)
    }

    func testRequestWithUnrecordedBodyIsNotReplayed() {
        let request = ReplayTestFixtures.liveRequest(method: "POST", url: transfersURL, jsonBody: #"{"amount":1}"#)

        XCTAssertFalse(ReplayURLProtocol.canInit(with: session.dataTask(with: request)))
    }

    func testServedResponseAndMismatchAreReportedToTheActivityJournal() {
        let replayedRequest = ReplayTestFixtures.liveRequest(method: "POST", url: transfersURL, jsonBody: #"{"amount":900}"#)
        let unmatchedTask = session.dataTask(
            with: ReplayTestFixtures.liveRequest(method: "POST", url: transfersURL, jsonBody: #"{"amount":1}"#)
        )

        _ = replayedResponseBody { completionHandler in
            self.session.dataTask(with: replayedRequest, completionHandler: completionHandler)
        }
        _ = ReplayURLProtocol.canInit(with: unmatchedTask)
        _ = ReplayURLProtocol.canInit(with: unmatchedTask)

        var activity = ReplayActivity()
        let subscription = ReplayActivityJournal.shared.activityPublisher.sink { activity = $0 }
        subscription.cancel()

        XCTAssertEqual(activity.servedCountsByInteractionID, ["large": 1])
        XCTAssertEqual(activity.mismatchRecords.map(\.occurrenceCount), [1])
        XCTAssertEqual(activity.mismatchRecords.first?.mismatch.differences, [.bodyField("amount")])
    }

    private func replayedResponseBody(
        of makeTask: (@escaping (Data?, URLResponse?, Error?) -> Void) -> URLSessionTask
    ) -> String? {
        let completion = expectation(description: "replayed response received")
        var responseBody: String?

        makeTask { data, _, _ in
            responseBody = data.flatMap { String(data: $0, encoding: .utf8) }
            completion.fulfill()
        }.resume()

        wait(for: [completion], timeout: 5)
        return responseBody
    }
}
