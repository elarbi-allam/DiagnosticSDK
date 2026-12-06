import XCTest
@testable import DiagnosticSDK

final class ReplayRecordingAvailabilityTests: XCTestCase {

    func testCompleteResponseIsReplayable() {
        XCTAssertEqual(availability(of: makeResponse()), .replayable)
    }

    func testBodyOverTheCaptureLimitIsReportedWithItsSize() {
        let response = makeResponse(bodySizeBytes: 3_500_000, bodyCaptureLimitBytes: 2_097_152, bodyOmission: .sizeLimitExceeded)

        XCTAssertEqual(availability(of: response), .responseBodyOverCaptureLimit(bodySizeBytes: 3_500_000, captureLimitBytes: 2_097_152))
    }

    func testBodyRemovedByTheMemoryBudgetIsReportedAsSuch() {
        XCTAssertEqual(availability(of: makeResponse(bodyOmission: .memoryBudget)), .responseBodyDroppedForMemoryBudget)
    }

    func testImageIsReportedAsNotCaptured() {
        let response = makeResponse(contentType: "image/png", bodyOmission: .binaryContent)

        XCTAssertEqual(availability(of: response), .binaryResponseBodyNotCaptured(isImage: true))
    }

    func testNetworkFailureIsReplayableButCancellationIsNot() {
        let timeout = ResponseDetails(
            status: 0, headers: nil, bodyBase64: nil, bodySizeBytes: 0, errorDescription: "The request timed out.",
            networkError: CapturedNetworkError(domain: NSURLErrorDomain, code: URLError.timedOut.rawValue)
        )
        let cancellation = ResponseDetails(
            status: 0, headers: nil, bodyBase64: nil, bodySizeBytes: 0, errorDescription: "cancelled",
            networkError: CapturedNetworkError(domain: NSURLErrorDomain, code: URLError.cancelled.rawValue)
        )

        XCTAssertEqual(availability(of: timeout), .replayableNetworkFailure)
        XCTAssertTrue(availability(of: timeout).isReplayable)
        XCTAssertEqual(availability(of: cancellation), .cancelledByApplication)
        XCTAssertFalse(availability(of: cancellation).isReplayable)
    }

    func testFailureWithoutCapturedErrorKeepsTheLegacyClassification() {
        let legacyFailure = ResponseDetails(status: 0, headers: nil, bodyBase64: nil, bodySizeBytes: 0, errorDescription: "offline")

        XCTAssertEqual(availability(of: legacyFailure), .noResponse)
    }

    private func availability(of response: ResponseDetails) -> ReplayRecordingAvailability {
        var interaction = NetworkInteraction(
            request: RequestDetails(url: "https://api.example.com/feed", method: "GET", headers: [:], bodyBase64: nil, bodySizeBytes: 0)
        )
        interaction.response = response
        return ReplayRecordingAvailability(of: interaction)
    }

    private func makeResponse(
        contentType: String = "application/json",
        bodySizeBytes: Int = 2,
        bodyCaptureLimitBytes: Int? = nil,
        bodyOmission: CapturedBodyOmission? = nil
    ) -> ResponseDetails {
        ResponseDetails(
            status: 200,
            headers: ["Content-Type": contentType],
            bodyBase64: bodyOmission == nil ? "{}" : nil,
            bodySizeBytes: bodySizeBytes,
            errorDescription: nil,
            bodyEncoding: bodyOmission == nil ? .text : nil,
            bodyCaptureLimitBytes: bodyCaptureLimitBytes,
            bodyOmission: bodyOmission
        )
    }
}
