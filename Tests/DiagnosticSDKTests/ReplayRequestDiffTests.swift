import XCTest
@testable import DiagnosticSDK

final class ReplayRequestDiffTests: XCTestCase {

    func testIdenticalLinesProduceNoDifference() {
        let rows = TextLineDiff.alignedRows(old: ["a", "b"], new: ["a", "b"])

        XCTAssertEqual(rows.count, 2)
        XCTAssertFalse(rows.contains(where: \.isDifference))
    }

    func testChangedLineIsPairedAndHighlightsOnlyTheChangedCharacters() {
        let rows = TextLineDiff.alignedRows(old: ["{", #"  "id" : 1,"#, "}"], new: ["{", #"  "id" : 42,"#, "}"])

        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[1].oldLine?.changedCharacterRange, NSRange(location: 9, length: 1))
        XCTAssertEqual(rows[1].newLine?.changedCharacterRange, NSRange(location: 9, length: 2))
        XCTAssertTrue(rows[1].isDifference)
        XCTAssertFalse(rows[0].isDifference)
    }

    func testInsertedAndRemovedLinesGetAnEmptyCounterpart() {
        let rows = TextLineDiff.alignedRows(old: ["a", "b", "c"], new: ["a", "c", "d"])

        XCTAssertEqual(rows.map { $0.oldLine?.text }, ["a", "b", "c", nil])
        XCTAssertEqual(rows.map { $0.newLine?.text }, ["a", nil, "c", "d"])
        XCTAssertNil(rows[1].oldLine?.changedCharacterRange)
    }

    func testCompletelyDifferentLargeContentFallsBackToWholesaleReplacement() {
        let oldLines = (0..<1_500).map { "old \($0)" }
        let newLines = (0..<1_500).map { "new \($0)" }

        let rows = TextLineDiff.alignedRows(old: oldLines, new: newLines)

        XCTAssertEqual(rows.count, 1_500)
        XCTAssertTrue(rows.allSatisfy(\.isDifference))
    }

    func testChangedCharacterRangeRespectsComposedCharacters() {
        let ranges = TextLineDiff.changedCharacterRanges(old: "name: 👍🏽", new: "name: 👍🏿")

        XCTAssertEqual(ranges.old, NSRange(location: 6, length: 4))
        XCTAssertEqual(ranges.new, NSRange(location: 6, length: 4))
    }

    func testJSONBodiesAreComparedIgnoringKeyOrder() {
        let diffs = sectionDiffs(
            live: makeRequest(body: #"{"b":2,"a":1}"#, contentType: "application/json"),
            recorded: makeRequest(body: #"{"a":1,"b":3}"#, contentType: "application/json")
        )

        let bodyDiff = diffs.first { $0.section == .body }
        XCTAssertEqual(bodyDiff?.differenceCount, 1)
        XCTAssertEqual(bodyDiff?.rows.compactMap { $0.newLine?.isChanged == true ? $0.newLine?.text : nil }, [#"  "b" : 2"#])
    }

    func testFormBodiesAreSortedAndDecoded() {
        let lines = ReplayRequestDiffLines(request: makeRequest(body: "z=last&a=hello+world", contentType: "application/x-www-form-urlencoded"))

        XCTAssertEqual(lines.lines(in: .body), ["a = hello world", "z = last"])
    }

    func testGraphQLQueryIsShownLineByLineBeforeItsVariables() {
        let body = #"{"query":"query Profile {\n  me { id }\n}","variables":{"id":1}}"#

        let lines = ReplayRequestDiffLines(request: makeRequest(body: body, contentType: "application/json")).lines(in: .body)

        XCTAssertEqual(Array(lines.prefix(4)), ["query:", "  query Profile {", "    me { id }", "  }"])
        XCTAssertTrue(lines.contains(#"  "variables" : {"#))
    }

    func testBinaryBodiesAreSummarizedWithAFingerprint() {
        let pngHeader = Data([0x89, 0x50, 0x4E, 0x47, 0x00, 0x01])
        let request = RequestDetails(
            url: "https://api.example.com/avatar",
            method: "PUT",
            headers: ["Content-Type": "image/png"],
            bodyBase64: pngHeader.base64EncodedString(),
            bodySizeBytes: pngHeader.count,
            bodyEncoding: .base64
        )

        let lines = ReplayRequestDiffLines(request: request).lines(in: .body)

        XCTAssertEqual(lines.first, "[Binary content]")
        XCTAssertEqual(lines[1], "type: image/png")
        XCTAssertTrue(lines[3].hasPrefix("sha-256: "))
    }

    func testURLQueryAndHeadersAreNormalized() {
        let request = RequestDetails(
            url: "https://api.example.com:8443/feed?page=2&sort=new",
            method: "get",
            headers: ["X-Trace": "abc", "Accept": "application/json"],
            bodyBase64: nil,
            bodySizeBytes: 0
        )

        let lines = ReplayRequestDiffLines(request: request)

        XCTAssertEqual(lines.lines(in: .url), ["method: GET", "host: https://api.example.com:8443", "path: /feed"])
        XCTAssertEqual(lines.lines(in: .query), ["page = 2", "sort = new"])
        XCTAssertEqual(lines.lines(in: .headers), ["accept: application/json", "x-trace: abc"])
        XCTAssertEqual(lines.lines(in: .body), [])
    }

    func testDifferencesAreCountedAsBlocks() {
        let diffs = sectionDiffs(
            live: makeRequest(url: "https://api.example.com/feed?a=1&b=2&c=3&d=9"),
            recorded: makeRequest(url: "https://api.example.com/feed?a=0&b=2&c=3&d=4")
        )

        let queryDiff = diffs.first { $0.section == .query }
        XCTAssertEqual(queryDiff?.differenceStartRowIndices, [0, 3])
    }

    private func sectionDiffs(live: RequestDetails, recorded: RequestDetails) -> [ReplaySectionDiff] {
        ReplayRequestDiffer.sectionDiffs(live: live, recorded: recorded)
    }

    private func makeRequest(
        url: String = "https://api.example.com/cart",
        body: String? = nil,
        contentType: String? = nil
    ) -> RequestDetails {
        RequestDetails(
            url: url,
            method: body == nil ? "GET" : "POST",
            headers: contentType.map { ["Content-Type": $0] },
            bodyBase64: body.map { Data($0.utf8).base64EncodedString() },
            bodySizeBytes: body?.utf8.count ?? 0,
            bodyEncoding: body == nil ? nil : .base64
        )
    }
}
