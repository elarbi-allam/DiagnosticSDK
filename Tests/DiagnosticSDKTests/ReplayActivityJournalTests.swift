import Combine
import XCTest
@testable import DiagnosticSDK

final class ReplayActivityJournalTests: XCTestCase {

    private let journal = ReplayActivityJournal()
    private let traceActivationID = UUID()
    private let mismatch = ReplayMismatch(
        route: ReplayRoute(method: "POST", path: "/v1/transfers"),
        closestInteractionID: "transfer",
        differences: [.bodyField("nonce")]
    )

    func testCountsEveryServedResponseOfAnInteraction() {
        journal.recordServedInteraction(withID: "accounts", traceActivationID: traceActivationID)
        journal.recordServedInteraction(withID: "accounts", traceActivationID: traceActivationID)

        XCTAssertEqual(currentActivity().servedCountsByInteractionID, ["accounts": 2])
    }

    func testRepeatedMismatchIsCountedOnASingleRecord() {
        let lastOccurrenceDate = Date(timeIntervalSince1970: 20)

        journal.recordMismatch(mismatch, at: Date(timeIntervalSince1970: 10), traceActivationID: traceActivationID)
        journal.recordMismatch(mismatch, at: lastOccurrenceDate, traceActivationID: traceActivationID)

        XCTAssertEqual(currentActivity().mismatchRecords, [
            ReplayMismatchRecord(mismatch: mismatch, occurrenceCount: 2, lastOccurredAt: lastOccurrenceDate)
        ])
    }

    func testNewTraceActivationStartsWithEmptyActivity() {
        journal.recordServedInteraction(withID: "accounts", traceActivationID: traceActivationID)
        journal.recordMismatch(mismatch, traceActivationID: traceActivationID)

        journal.resetActivity(for: UUID())

        XCTAssertEqual(currentActivity(), ReplayActivity())
    }

    func testResettingTheCurrentTraceActivationKeepsItsActivity() {
        journal.recordServedInteraction(withID: "accounts", traceActivationID: traceActivationID)

        journal.resetActivity(for: traceActivationID)

        XCTAssertEqual(currentActivity().servedCountsByInteractionID, ["accounts": 1])
    }

    private func currentActivity() -> ReplayActivity {
        var currentActivity = ReplayActivity()
        let subscription = journal.activityPublisher.sink { currentActivity = $0 }
        subscription.cancel()
        return currentActivity
    }
}
