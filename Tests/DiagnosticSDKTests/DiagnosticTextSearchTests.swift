import Combine
import XCTest
@testable import DiagnosticSDK

final class DiagnosticTextSearchTests: XCTestCase {

    func testTextSearchFindsEveryMatchIgnoringCase() {
        let matchingRanges = DiagnosticTextSearch.matchingRanges(of: "token", in: "Token: abc, refreshTOKEN: def")

        XCTAssertEqual(matchingRanges, [NSRange(location: 0, length: 5), NSRange(location: 19, length: 5)])
        XCTAssertTrue(DiagnosticTextSearch.matchingRanges(of: "", in: "anything").isEmpty)
    }

    func testTextSearchStopsAtTheMatchLimit() {
        let text = String(repeating: "a", count: DiagnosticTextSearch.maximumMatchCount + 50)

        XCTAssertEqual(DiagnosticTextSearch.matchingRanges(of: "a", in: text).count, DiagnosticTextSearch.maximumMatchCount)
    }

    func testTreeSearchMatchesKeysAndScalarValuesInDisplayOrder() {
        let root = DiagnosticJSONParser.parse(Data(#"{"user":{"name":"Rabat","city":"rabat"},"items":[{"label":"Shoes"}],"count":12}"#.utf8))!

        XCTAssertEqual(
            DiagnosticTextSearch.matchingPaths(of: "rabat", in: root).map(\.displayText),
            ["user.name", "user.city"]
        )
        XCTAssertEqual(DiagnosticTextSearch.matchingPaths(of: "item", in: root).map(\.displayText), ["items"])
        XCTAssertEqual(DiagnosticTextSearch.matchingPaths(of: "12", in: root).map(\.displayText), ["count"])
    }

    func testAncestorPathsLeadFromTheRootToTheParent() {
        let path = DiagnosticJSONPath.root.appending(.key("items")).appending(.index(0)).appending(.key("label"))

        XCTAssertEqual(DiagnosticTextSearch.ancestorPaths(of: path).map(\.displayText), ["root", "items", "items[0]"])
    }

    func testSearchMatchesFollowTheActivePresentation() {
        let document = DiagnosticJSONDocument(jsonText: #"{"city":"Rabat"}"#)!
        let text = DiagnosticFullScreenText.json(document)

        XCTAssertEqual(DiagnosticFullScreenSearchMatches(query: "rabat", in: text, presentation: .tree), .jsonPaths([.root.appending(.key("city"))]))
        XCTAssertEqual(DiagnosticFullScreenSearchMatches(query: "rabat", in: text, presentation: .text).count, 1)
        XCTAssertEqual(DiagnosticFullScreenSearchMatches(query: "", in: text, presentation: .text), .none)
    }

    @MainActor
    func testSearchNavigationWrapsAroundTheMatches() {
        let viewModel = DiagnosticFullScreenSearchViewModel(text: .plain("one two one two one"))
        let matchesReceived = expectation(description: "Search matches received")
        let matchesCancellable = viewModel.$matches.dropFirst().sink { _ in matchesReceived.fulfill() }

        viewModel.presentSearch()
        viewModel.query = "one"
        wait(for: [matchesReceived], timeout: 2)
        matchesCancellable.cancel()

        XCTAssertEqual(viewModel.matchPositionDescription, "1 of 3")
        viewModel.showPreviousMatch()
        XCTAssertEqual(viewModel.currentTextMatchRange, NSRange(location: 16, length: 3))
        viewModel.showNextMatch()
        XCTAssertEqual(viewModel.matchPositionDescription, "1 of 3")

        viewModel.dismissSearch()
        XCTAssertEqual(viewModel.matches, .none)
        XCTAssertNil(viewModel.matchPositionDescription)
    }
}
