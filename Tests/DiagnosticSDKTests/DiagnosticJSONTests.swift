import XCTest
@testable import DiagnosticSDK

final class DiagnosticJSONTests: XCTestCase {

    func testParserKeepsTheServerKeyOrderAndRawNumbers() {
        let value = DiagnosticJSONParser.parse(Data(#"{"zeta":1.10,"alpha":[true,null],"mid":"x"}"#.utf8))

        XCTAssertEqual(value, .object([
            DiagnosticJSONMember(key: "zeta", value: .number("1.10")),
            DiagnosticJSONMember(key: "alpha", value: .array([.bool(true), .null])),
            DiagnosticJSONMember(key: "mid", value: .string("x"))
        ]))
    }

    func testParserDecodesEscapesAndSurrogatePairs() {
        let value = DiagnosticJSONParser.parse(Data(#""line\nbreak \"quoted\" é 😀 a\/b""#.utf8))

        XCTAssertEqual(value, .string("line\nbreak \"quoted\" é 😀 a/b"))
    }

    func testParserRejectsInvalidDocuments() {
        for invalidJSON in [#"{"a":1,}"#, #"{"a" 1}"#, "[1 2]", "01x", #""unterminated"#, "tru", #"{"a":1} trailing"#, ""] {
            XCTAssertNil(DiagnosticJSONParser.parse(Data(invalidJSON.utf8)), invalidJSON)
        }
    }

    func testParserRejectsExcessiveNesting() {
        let deeplyNestedJSON = String(repeating: "[", count: 600) + String(repeating: "]", count: 600)

        XCTAssertNil(DiagnosticJSONParser.parse(Data(deeplyNestedJSON.utf8)))
    }

    func testXMLTreeRejectsExcessiveNesting() {
        func nestedXML(depth: Int) -> Data {
            Data((String(repeating: "<a>", count: depth) + String(repeating: "</a>", count: depth)).utf8)
        }

        XCTAssertNotNil(DiagnosticXMLTree.value(parsing: nestedXML(depth: DiagnosticJSONParser.maximumNestingDepth)))
        XCTAssertNil(DiagnosticXMLTree.value(parsing: nestedXML(depth: 20_000)))
    }

    func testPrinterIndentsInOriginalOrder() {
        let document = DiagnosticJSONDocument(jsonText: #"{"b":{"c":[1,"two"]},"a":{},"d":"q\"uote"}"#)

        XCTAssertEqual(document?.prettyJSON, """
        {
          "b": {
            "c": [
              1,
              "two"
            ]
          },
          "a": {},
          "d": "q\\"uote"
        }
        """)
    }

    func testPrinterTypesEveryToken() {
        let lines = DiagnosticJSONPrinter.lines(of: .object([DiagnosticJSONMember(key: "flag", value: .bool(false))]))

        XCTAssertEqual(lines[1].tokens.map(\.kind), [.key, .punctuation, .literal])
        XCTAssertEqual(lines[1].depth, 1)
    }

    func testPathsRenderForDisplayAndForReplayMatching() {
        let path = DiagnosticJSONPath.root
            .appending(.key("data"))
            .appending(.key("items"))
            .appending(.index(3))
            .appending(.key("unit price"))

        XCTAssertEqual(path.displayText, #"data.items[3]["unit price"]"#)
        XCTAssertEqual(path.replayFieldKey, "data.items[3].unit price")
        XCTAssertEqual(ReplayIgnoredField.bodyField(at: path, scope: .everywhere).fieldPattern, "data.items[].unit price")
    }

    func testSmallTreeOpensEveryLevel() {
        let root = DiagnosticJSONParser.parse(Data(#"{"user":{"address":{"city":"Rabat"}},"ok":true}"#.utf8))!

        let rows = DiagnosticJSONTree.rows(of: root, expandedPaths: DiagnosticJSONTree.initiallyExpandedPaths(of: root))

        XCTAssertEqual(rows.map(\.path.displayText), ["root", "user", "user.address", "user.address.city", "ok"])
    }

    func testLargeTreeOpensTwoLevelsAndTogglesBranches() {
        let items = (0..<200).map { #"{"id":\#($0),"tags":["a"]}"# }.joined(separator: ",")
        let root = DiagnosticJSONParser.parse(Data(#"{"page":{"items":[\#(items)]}}"#.utf8))!
        var expandedPaths = DiagnosticJSONTree.initiallyExpandedPaths(of: root)

        XCTAssertEqual(DiagnosticJSONTree.rows(of: root, expandedPaths: expandedPaths).map(\.path.displayText), ["root", "page", "page.items"])

        expandedPaths.insert(DiagnosticJSONPath.root.appending(.key("page")).appending(.key("items")))

        XCTAssertEqual(DiagnosticJSONTree.rows(of: root, expandedPaths: expandedPaths).count, 203)
    }

    func testOnlyLongScalarValuesAreTruncatable() {
        XCTAssertTrue(DiagnosticJSONTree.isLongValue(.string(String(repeating: "x", count: 300))))
        XCTAssertFalse(DiagnosticJSONTree.isLongValue(.string("short")))
        XCTAssertFalse(DiagnosticJSONTree.isLongValue(.array([])))
    }

    func testBodyFormattingKeepsKeyOrderAndScopesRequestBodiesToTheEndpoint() {
        let request = RequestDetails(
            url: "https://api.example.com/orders?page=1",
            method: "post",
            headers: ["Content-Type": "application/json"],
            bodyBase64: #"{"z":1,"a":2}"#,
            bodySizeBytes: 13,
            bodyEncoding: .text
        )

        guard case .json(let document) = request.formattedBody.withReplayFieldEndpoint(ReplayEndpoint(recordedRequest: request)) else {
            return XCTFail("Expected a JSON body")
        }
        XCTAssertEqual(document.prettyJSON, "{\n  \"z\": 1,\n  \"a\": 2\n}")
        XCTAssertEqual(document.replayFieldEndpoint, ReplayEndpoint(method: "POST", path: "/orders"))
    }
}
