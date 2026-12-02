import XCTest
@testable import DiagnosticSDK

@MainActor
final class InteractionComparisonTests: XCTestCase {

    func testSelectionComparesTheSelectedRequestOnTopAndRefusesItself() {
        let selection = InteractionComparisonSelection()
        let first = ComparedInteraction(interaction: makeInteraction(url: "https://api.example.com/feed", startedAt: 1), origin: .live)
        let second = ComparedInteraction(interaction: makeInteraction(url: "https://api.example.com/feed", startedAt: 2), origin: .history(sessionTitle: "Monday"))

        XCTAssertNil(selection.comparison(with: second))

        selection.select(first)

        XCTAssertNil(selection.comparison(with: first))
        XCTAssertEqual(selection.comparison(with: second)?.top.id, first.id)
        XCTAssertEqual(selection.comparison(with: second)?.bottom.id, second.id)
        XCTAssertEqual(selection.comparison(with: second)?.swapped.top.id, second.id)
    }

    func testTappedReferenceIsComparedWithoutLoadingTheSelectedRequestAgain() {
        let selection = InteractionComparisonSelection()
        let selectedInteraction = makeInteraction(url: "https://api.example.com/feed", startedAt: 1)
        let tappedInteraction = makeInteraction(url: "https://api.example.com/feed", startedAt: 2)
        var loadedPayloadCount = 0
        let selectedReference = ComparableInteractionReference(interactionID: selectedInteraction.id, origin: .live) {
            loadedPayloadCount += 1
            return selectedInteraction
        }
        let tappedReference = ComparableInteractionReference(interactionID: tappedInteraction.id, origin: .live) { tappedInteraction }
        selection.select(ComparedInteraction(interaction: selectedInteraction, origin: .live))

        XCTAssertNil(selection.comparison(with: selectedReference))
        XCTAssertEqual(loadedPayloadCount, 0)
        XCTAssertEqual(selection.comparison(with: tappedReference)?.bottom.id, tappedReference.comparedInteractionID)
    }

    func testSameInteractionFromDifferentOriginsIsNotTheSameComparedRequest() {
        let interaction = makeInteraction(url: "https://api.example.com/feed", startedAt: 1)

        let fromHistory = ComparedInteraction(interaction: interaction, origin: .history(sessionTitle: "Monday"))
        let fromRecording = ComparedInteraction(interaction: interaction, origin: .recording(traceTitle: "Monday"))

        XCTAssertNotEqual(fromHistory.id, fromRecording.id)
    }

    private func makeInteraction(url: String, startedAt: TimeInterval) -> NetworkInteraction {
        NetworkInteraction(
            request: RequestDetails(url: url, method: "GET", headers: nil, bodyBase64: nil, bodySizeBytes: 0),
            startedAt: Date(timeIntervalSince1970: startedAt)
        )
    }
}
