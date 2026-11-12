import XCTest
@testable import DiagnosticSDK

final class ReplayTimelineCursorTests: XCTestCase {

    func testReturnsNoPositionWithoutCandidates() {
        let cursor = ReplayTimelineCursor()

        XCTAssertNil(cursor.nextPosition(amongCandidatePositions: [], stateChangePositions: []))
    }

    func testServesIdenticalOccurrencesInRecordedOrderThenKeepsTheLastOne() {
        var cursor = ReplayTimelineCursor()

        let servedPositions = (1...4).map { _ in serveNext(from: &cursor, candidatePositions: [0, 1, 2]) }

        XCTAssertEqual(servedPositions, [0, 1, 2, 2])
    }

    func testMovesToOccurrencesRecordedAfterTheServedStateChange() {
        var cursor = ReplayTimelineCursor()
        let readPositions = [0, 1, 3]
        let stateChangePositions = [2]

        XCTAssertEqual(serveNext(from: &cursor, candidatePositions: readPositions, stateChangePositions: stateChangePositions), 0)
        cursor.markServed(position: 2, changesServerState: true)

        XCTAssertEqual(serveNext(from: &cursor, candidatePositions: readPositions, stateChangePositions: stateChangePositions), 3)
    }

    func testExtraLiveCallsNeverReachOccurrencesRecordedAfterAnUnservedStateChange() {
        var cursor = ReplayTimelineCursor()

        let servedPositions = (1...3).map { _ in
            serveNext(from: &cursor, candidatePositions: [0, 1, 3], stateChangePositions: [2])
        }

        XCTAssertEqual(servedPositions, [0, 1, 1])
    }

    func testServesRepeatedStateChangesInRecordedOrder() {
        var cursor = ReplayTimelineCursor()
        let stateChangePositions = [1, 3]

        let servedPositions = (1...3).map { _ in
            serveNext(
                from: &cursor,
                candidatePositions: stateChangePositions,
                stateChangePositions: stateChangePositions,
                changesServerState: true
            )
        }

        XCTAssertEqual(servedPositions, [1, 3, 3])
    }

    func testFallsBackToTheLatestOccurrenceRecordedBeforeTheCurrentStage() {
        var cursor = ReplayTimelineCursor()
        cursor.markServed(position: 2, changesServerState: true)

        let position = cursor.nextPosition(amongCandidatePositions: [0, 1], stateChangePositions: [2])

        XCTAssertEqual(position, 1)
    }

    func testFallsBackToTheFirstLaterOccurrenceWhenNoneWasRecordedYet() {
        let cursor = ReplayTimelineCursor()

        let position = cursor.nextPosition(amongCandidatePositions: [3, 4], stateChangePositions: [2])

        XCTAssertEqual(position, 3)
    }

    func testCursorNeverMovesBackToAnEarlierStateChange() {
        var cursor = ReplayTimelineCursor()
        cursor.markServed(position: 4, changesServerState: true)
        cursor.markServed(position: 1, changesServerState: true)

        let position = cursor.nextPosition(amongCandidatePositions: [2, 5], stateChangePositions: [1, 4])

        XCTAssertEqual(position, 5)
    }

    private func serveNext(
        from cursor: inout ReplayTimelineCursor,
        candidatePositions: [Int],
        stateChangePositions: [Int] = [],
        changesServerState: Bool = false
    ) -> Int? {
        let position = cursor.nextPosition(
            amongCandidatePositions: candidatePositions,
            stateChangePositions: stateChangePositions
        )
        if let position {
            cursor.markServed(position: position, changesServerState: changesServerState)
        }
        return position
    }
}
