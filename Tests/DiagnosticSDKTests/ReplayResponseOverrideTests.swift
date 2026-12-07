import XCTest
@testable import DiagnosticSDK

final class ReplayResponseOverrideTests: XCTestCase {

    private let profile: DiagnosticJSONValue = .object([
        DiagnosticJSONMember(key: "isPremium", value: .bool(false)),
        DiagnosticJSONMember(key: "orders", value: .array([.number("1"), .number("2")]))
    ])

    func testValueCanBeReplacedAtANestedPath() {
        let path = DiagnosticJSONPath.root.appending(.key("orders")).appending(.index(1))

        let editedProfile = profile.replacingValue(at: path, with: .number("42"))

        XCTAssertEqual(editedProfile.value(at: path), .number("42"))
        XCTAssertEqual(editedProfile.value(at: DiagnosticJSONPath.root.appending(.key("isPremium"))), .bool(false))
    }

    func testValueCanBeRemovedFromAnObjectAndAList() {
        let editedProfile = profile
            .removingValue(at: DiagnosticJSONPath.root.appending(.key("isPremium")))
            .removingValue(at: DiagnosticJSONPath.root.appending(.key("orders")).appending(.index(0)))

        XCTAssertEqual(editedProfile, .object([DiagnosticJSONMember(key: "orders", value: .array([.number("2")]))]))
    }

    func testUnknownPathLeavesTheValueUnchanged() {
        let unknownPath = DiagnosticJSONPath.root.appending(.key("missing")).appending(.index(3))

        XCTAssertEqual(profile.replacingValue(at: unknownPath, with: .null), profile)
        XCTAssertNil(profile.value(at: unknownPath))
    }

    func testKeyCanBeRenamedWithoutTouchingItsValue() {
        let renamedProfile = profile.renamingKey(at: DiagnosticJSONPath.root.appending(.key("isPremium")), to: "premium")

        XCTAssertEqual(renamedProfile.value(at: DiagnosticJSONPath.root.appending(.key("premium"))), .bool(false))
        XCTAssertNil(renamedProfile.value(at: DiagnosticJSONPath.root.appending(.key("isPremium"))))
    }

    func testRenamingToAnExistingKeyIsRefused() {
        XCTAssertEqual(profile.renamingKey(at: DiagnosticJSONPath.root.appending(.key("isPremium")), to: "orders"), profile)
    }

    func testFieldsAndItemsCanBeAdded() {
        let newKey = profile.availableMemberKey(basedOn: "orders", inObjectAt: .root)
        let editedProfile = profile
            .insertingMember(DiagnosticJSONMember(key: newKey, value: .null), intoObjectAt: .root)
            .appendingElement(.number("3"), toArrayAt: DiagnosticJSONPath.root.appending(.key("orders")))

        XCTAssertEqual(newKey, "orders2")
        XCTAssertEqual(editedProfile.value(at: DiagnosticJSONPath.root.appending(.key("orders2"))), .null)
        XCTAssertEqual(editedProfile.value(at: DiagnosticJSONPath.root.appending(.key("orders")))?.childCount, 3)
    }

    func testEditedTextKeepsTheTypeOfStringsAndNumbers() {
        XCTAssertEqual(DiagnosticJSONValue.string("a").replacingScalar(withEditedText: "42"), .string("42"))
        XCTAssertEqual(DiagnosticJSONValue.number("1").replacingScalar(withEditedText: "2.5"), .number("2.5"))
        XCTAssertNil(DiagnosticJSONValue.number("1").replacingScalar(withEditedText: "abc"))
    }

    func testEditedTextOfLiteralsIsInferred() {
        XCTAssertEqual(DiagnosticJSONValue.null.replacingScalar(withEditedText: "true"), .bool(true))
        XCTAssertEqual(DiagnosticJSONValue.bool(true).replacingScalar(withEditedText: "12"), .number("12"))
        XCTAssertEqual(DiagnosticJSONValue.bool(false).replacingScalar(withEditedText: "hello"), .string("hello"))
    }

    func testOverriddenResponseReplacesOnlyItsInteraction() {
        let trace = makeTrace(interactionIDs: ["profile", "feed"]).settingResponseOverride(
            ReplayResponseOverride(status: 401, headers: ["Content-Type": "application/json"], body: "{}"),
            forInteractionID: "profile"
        )

        let replayedTrace = trace.applyingResponseOverrides()

        XCTAssertEqual(replayedTrace.interaction(withID: "profile")?.response?.status, 401)
        XCTAssertEqual(replayedTrace.interaction(withID: "feed")?.response?.status, 200)
        XCTAssertEqual(trace.interaction(withID: "profile")?.response?.status, 200)
    }

    func testSimulatedNetworkFailureIsReplayable() throws {
        let trace = makeTrace(interactionIDs: ["payment"]).settingResponseOverride(
            ReplayResponseOverride(networkError: CapturedNetworkError(domain: NSURLErrorDomain, code: URLError.notConnectedToInternet.rawValue)),
            forInteractionID: "payment"
        )

        let replayedInteraction = try XCTUnwrap(trace.applyingResponseOverrides().interaction(withID: "payment"))

        XCTAssertEqual(ReplayRecordingAvailability(of: replayedInteraction), .replayableNetworkFailure)
    }

    func testSimulatedNetworkFailureCarriesItsSystemMessage() throws {
        let trace = makeTrace(interactionIDs: ["payment"]).settingResponseOverride(
            ReplayResponseOverride(
                networkError: CapturedNetworkError(domain: NSURLErrorDomain, code: URLError.notConnectedToInternet.rawValue),
                networkErrorDescription: "The Internet connection appears to be offline."
            ),
            forInteractionID: "payment"
        )

        let replayedResponse = try XCTUnwrap(trace.applyingResponseOverrides().interaction(withID: "payment")?.response)

        XCTAssertEqual(replayedResponse.errorDescription, "The Internet connection appears to be offline.")
    }

    func testRestoringTheOriginalSessionDropsEveryOverride() {
        let trace = makeTrace(interactionIDs: ["profile"])
            .settingResponseOverride(ReplayResponseOverride(status: 500, headers: ["A": "B"], body: nil), forInteractionID: "profile")

        XCTAssertTrue(trace.hasResponseOverrides)
        XCTAssertFalse(trace.removingResponseOverrides().hasResponseOverrides)
        XCTAssertFalse(trace.settingResponseOverride(nil, forInteractionID: "profile").hasResponseOverrides)
    }

    func testOverridesSurviveAJSONRoundTrip() throws {
        let trace = makeTrace(interactionIDs: ["profile"])
            .settingResponseOverride(ReplayResponseOverride(status: 503, headers: ["Retry-After": "5"], body: "{}"), forInteractionID: "profile")

        let decodedTrace = try SessionTraceJSONCodec.decode(from: SessionTraceJSONCodec.encode(trace))

        XCTAssertEqual(decodedTrace.responseOverrides, trace.responseOverrides)
    }

    private func makeTrace(interactionIDs: [String]) -> SessionTrace {
        var trace = SessionTrace()
        let screen = ScreenNode(name: "Home")
        screen.networkInteractions = interactionIDs.map { interactionID in
            var interaction = NetworkInteraction(
                id: interactionID,
                request: RequestDetails(url: "https://api.example.com/\(interactionID)", method: "GET", headers: [:], bodyBase64: nil, bodySizeBytes: 0)
            )
            interaction.response = ResponseDetails(
                status: 200,
                headers: ["Content-Type": "application/json"],
                bodyBase64: "{}",
                bodySizeBytes: 2,
                errorDescription: nil,
                bodyEncoding: .text
            )
            return interaction
        }
        trace.screens = [screen]
        return trace
    }
}
