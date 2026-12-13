import XCTest
@testable import DiagnosticSDK

final class SessionStoreBodyBudgetTests: XCTestCase {

    func testOldestBodiesAreDiscardedWhenTheBudgetIsExceeded() {
        let store = DiagnosticSessionStore(retainedBodyByteBudget: 12)

        store.save(event: makeEvent(captureId: "first", responseBody: "12345678"))
        store.save(event: makeEvent(captureId: "second", responseBody: "abcdefgh"))

        let firstResponse = store.getInteraction(byId: "first")?.response
        let secondResponse = store.getInteraction(byId: "second")?.response
        XCTAssertNil(firstResponse?.bodyBase64)
        XCTAssertEqual(firstResponse?.bodyOmission, .memoryBudget)
        XCTAssertEqual(firstResponse?.bodySizeBytes, 8)
        XCTAssertEqual(secondResponse?.bodyBase64, "abcdefgh")
        XCTAssertNil(secondResponse?.bodyOmission)
    }

    func testBodiesWithinTheBudgetAreKept() {
        let store = DiagnosticSessionStore(retainedBodyByteBudget: 64)

        store.save(event: makeEvent(captureId: "first", responseBody: "12345678"))
        store.save(event: makeEvent(captureId: "second", responseBody: "abcdefgh"))

        XCTAssertEqual(store.getInteraction(byId: "first")?.response?.bodyBase64, "12345678")
        XCTAssertEqual(store.getInteraction(byId: "second")?.response?.bodyBase64, "abcdefgh")
    }

    func testBodyCompletedAfterTheEvictionPassedItCanStillBeDiscardedLater() {
        let store = DiagnosticSessionStore(retainedBodyByteBudget: 12)

        store.beginInteraction(NetworkInteractionStart(
            id: "slow",
            startedAt: Date(),
            requestModel: RequestModel(url: "https://example.com/slow", method: "GET", headers: [:], body: nil),
            screenName: nil,
            screenVisitId: nil
        ))
        store.save(event: makeEvent(captureId: "first", responseBody: "12345678"))
        store.save(event: makeEvent(captureId: "second", responseBody: "abcdefgh"))
        store.save(event: makeEvent(captureId: "slow", responseBody: "slowbody"))
        store.save(event: makeEvent(captureId: "third", responseBody: "thirdone"))

        XCTAssertEqual(store.getInteraction(byId: "slow")?.response?.bodyOmission, .memoryBudget)
        XCTAssertEqual(store.getInteraction(byId: "third")?.response?.bodyBase64, "thirdone")
        XCTAssertEqual(store.makeSnapshot().discardedBodyCount, 3)
    }

    func testExportContainsTheRequestsSavedBeforeItWhileCaptureContinues() throws {
        let store = DiagnosticSessionStore()
        store.save(event: makeEvent(captureId: "before", responseBody: "before"))
        let exported = expectation(description: "Session exported")
        var exportedURL: URL?

        store.exportSessionForSharing { url in
            exportedURL = url
            exported.fulfill()
        }
        store.save(event: makeEvent(captureId: "after", responseBody: "after"))
        wait(for: [exported], timeout: 5)

        let fileURL = try XCTUnwrap(exportedURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }
        let exportedIDs = try SessionTraceJSONCodec.decode(from: Data(contentsOf: fileURL)).screens.flatMap(\.networkInteractions).map(\.id)
        XCTAssertEqual(exportedIDs, ["before"])
        XCTAssertNotNil(store.getInteraction(byId: "after"))
    }

    func testClearingTheSessionResetsTheDiscardedBodyCount() {
        let store = DiagnosticSessionStore(retainedBodyByteBudget: 12)
        store.save(event: makeEvent(captureId: "first", responseBody: "12345678"))
        store.save(event: makeEvent(captureId: "second", responseBody: "abcdefgh"))

        store.clearCurrentSessionContent()

        XCTAssertEqual(store.makeSnapshot().discardedBodyCount, 0)
    }

    private func makeEvent(captureId: String, responseBody: String) -> NetworkEvent {
        NetworkEvent(
            request: RequestModel(url: "https://example.com/\(captureId)", method: "GET", headers: [:], body: nil),
            response: ResponseModel(
                statusCode: 200,
                headers: ["Content-Type": "text/plain"],
                bodyBase64: responseBody,
                bodySizeBytes: responseBody.utf8.count,
                errorDescription: nil,
                bodyEncoding: .text
            ),
            timestamp: Date(),
            captureId: captureId
        )
    }
}
