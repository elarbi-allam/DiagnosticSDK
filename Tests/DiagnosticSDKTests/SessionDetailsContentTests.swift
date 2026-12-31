import XCTest
@testable import DiagnosticSDK

final class SessionDetailsContentTests: XCTestCase {

    private let startDate = Date(timeIntervalSince1970: 1_000)

    func testDetailsAreGroupedByRole() {
        let content = SessionDetailsContent(snapshot: makeSnapshot(interactions: []))

        XCTAssertEqual(content.groups.map(\.role), [.session, .application, .environment, .device, .sdk])
    }

    func testDurationEndsWithTheLastResponse() {
        let interactions = [makeInteraction(secondsAfterStart: 60, durationMs: 5_000), makeInteraction(secondsAfterStart: 10, durationMs: 100)]
        let content = SessionDetailsContent(snapshot: makeSnapshot(interactions: interactions))

        XCTAssertEqual(value(of: "Duration", in: content), "1m 5s")
        XCTAssertEqual(value(of: "Requests", in: content), "2")
    }

    func testMissingValuesAreShownAsUnavailable() {
        let content = SessionDetailsContent(snapshot: makeSnapshot(interactions: []))

        XCTAssertEqual(value(of: "Duration", in: content), "-")
        XCTAssertEqual(value(of: "Recorded with", in: content), "-")
        XCTAssertEqual(content.headline, "")
    }

    func testHeadlineSkipsTheValuesAnOlderFileDoesNotContain() throws {
        let content = SessionDetailsContent(session: try makeOlderSession())

        XCTAssertEqual(content.headline, "Version 1.0 · iPhone 14 Pro · iOS 17.0")
    }

    func testCopiedDetailsKeepTheRolesAndTheMissingValues() throws {
        let copiedText = SessionDetailsContent(session: try makeOlderSession()).plainText

        XCTAssertTrue(copiedText.contains("Application\nName: -\nVersion: 1.0"))
        XCTAssertTrue(copiedText.contains("DiagnosticSDK\nRecorded with: -"))
    }

    func testTheEnvironmentNameIsListedOnlyWhenTheAppProvidesIt() throws {
        var session = try makeOlderSession()
        XCTAssertEqual(environmentRowTitles(of: session), ["Configuration"])

        session.metadata.environmentName = "Staging"
        XCTAssertEqual(environmentRowTitles(of: session), ["Name", "Configuration"])
    }

    private func environmentRowTitles(of session: SessionTrace) -> [String]? {
        SessionDetailsContent(session: session).groups.first { $0.role == .environment }?.rows.map(\.title)
    }

    private func makeOlderSession() throws -> SessionTrace {
        var session = SessionTrace()
        session.metadata = try JSONDecoder().decode(
            TraceMetadata.self,
            from: Data(#"{"appVersion":"1.0","osVersion":"17.0","deviceModel":"iPhone15,2"}"#.utf8)
        )
        return session
    }

    private func value(of title: String, in content: SessionDetailsContent) -> String? {
        content.groups.flatMap(\.rows).first { $0.title == title }?.value
    }

    private func makeSnapshot(interactions: [DiagnosticSessionSnapshot.Interaction]) -> DiagnosticSessionSnapshot {
        DiagnosticSessionSnapshot(
            sessionId: "session",
            startedAt: startDate,
            metadata: DiagnosticSessionSnapshot.empty.metadata,
            screens: [DiagnosticSessionSnapshot.Screen(id: "home", name: "Home", enteredAt: startDate, exitedAt: nil, interactions: interactions)]
        )
    }

    private func makeInteraction(secondsAfterStart: TimeInterval, durationMs: Int) -> DiagnosticSessionSnapshot.Interaction {
        DiagnosticSessionSnapshot.Interaction(
            id: UUID().uuidString,
            startedAt: startDate.addingTimeInterval(secondsAfterStart),
            durationMs: durationMs,
            method: "GET",
            url: "https://example.com",
            status: 200,
            responseBodySizeBytes: 0,
            isMocked: false,
            responseAvailability: .received
        )
    }
}
