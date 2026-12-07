import XCTest
@testable import DiagnosticSDK

final class DiagnosticPerformanceBehaviorTests: XCTestCase {

    func testLargeDiffWithManyScatteredChangesKeepsTheUnchangedLines() {
        let oldLines = (0..<6_000).map { "\"field\($0)\": \($0)," }
        var newLines = oldLines
        for changedIndex in stride(from: 0, to: newLines.count, by: 4) {
            newLines[changedIndex] = "\"field\(changedIndex)\": \(changedIndex + 1),"
        }

        let rows = TextLineDiff.alignedRows(old: oldLines, new: newLines)

        XCTAssertEqual(rows.filter(\.isDifference).count, 1_500)
        XCTAssertEqual(rows.count, 6_000)
    }

    func testTogglingABranchGivesTheSameRowsAsAFullRebuild() throws {
        let root: DiagnosticJSONValue = .object([
            DiagnosticJSONMember(key: "profile", value: .object([
                DiagnosticJSONMember(key: "name", value: .string("Jane")),
                DiagnosticJSONMember(key: "tags", value: .array([.string("a"), .string("b")]))
            ])),
            DiagnosticJSONMember(key: "count", value: .number("2"))
        ])
        let profilePath = DiagnosticJSONPath.root.appending(.key("profile"))
        let expandedPaths: Set<DiagnosticJSONPath> = [.root, profilePath]
        let collapsedPaths: Set<DiagnosticJSONPath> = [.root]
        let expandedRows = DiagnosticJSONTree.rows(of: root, expandedPaths: expandedPaths)

        let collapsedRows = try XCTUnwrap(DiagnosticJSONTree.rows(afterTogglingRowAt: profilePath, in: expandedRows, expandedPaths: collapsedPaths))
        let reexpandedRows = try XCTUnwrap(DiagnosticJSONTree.rows(afterTogglingRowAt: profilePath, in: collapsedRows, expandedPaths: expandedPaths))

        XCTAssertEqual(collapsedRows, DiagnosticJSONTree.rows(of: root, expandedPaths: collapsedPaths))
        XCTAssertEqual(reexpandedRows, expandedRows)
    }

    func testLiveSessionDropsTheOldestRequestsAboveTheLimit() {
        let store = DiagnosticSessionStore(maximumInteractionCount: 10)

        for requestNumber in 0..<12 {
            store.save(event: makeEvent(captureId: "request-\(requestNumber)"))
        }

        let keptIDs = store.makeSnapshot().screens.flatMap(\.interactions).map(\.id)
        XCTAssertEqual(keptIDs.count, 10)
        XCTAssertEqual(keptIDs.first, "request-2")
        XCTAssertNil(store.getInteraction(byId: "request-0"))
        XCTAssertNotNil(store.getInteraction(byId: "request-11"))
    }

    func testConsoleLineSummarizesTheRequestOnOneLine() {
        var event = makeEvent(captureId: "profile", durationMs: 128)
        event.replayedRecordingID = "recorded"

        XCTAssertEqual(
            ConsoleStore.logLine(of: event).text,
            "[DiagnosticSDK] ✓ 200 GET /profile · api.example.com · 128 ms · 4 bytes · replayed"
        )
    }

    func testConsoleLineReportsATransportFailure() {
        let event = NetworkEvent(
            request: RequestModel(url: "https://api.example.com/feed", method: "get", headers: [:], body: nil),
            response: ResponseModel(statusCode: 0, headers: nil, bodyBase64: nil, bodySizeBytes: 0, errorDescription: "The request timed out."),
            timestamp: Date(),
            durationMs: 1_500
        )

        XCTAssertEqual(ConsoleStore.logLine(of: event).text, "[DiagnosticSDK] ✗ FAILED GET /feed · api.example.com · 1.5 s · The request timed out.")
    }

    private func makeEvent(captureId: String, durationMs: Int? = nil) -> NetworkEvent {
        NetworkEvent(
            request: RequestModel(url: "https://api.example.com/\(captureId)", method: "GET", headers: [:], body: nil),
            response: ResponseModel(
                statusCode: 200,
                headers: ["Content-Type": "text/plain"],
                bodyBase64: "body",
                bodySizeBytes: 4,
                errorDescription: nil,
                bodyEncoding: .text
            ),
            timestamp: Date(),
            durationMs: durationMs,
            captureId: captureId
        )
    }
}
