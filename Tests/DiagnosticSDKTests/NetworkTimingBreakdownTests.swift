import XCTest
@testable import DiagnosticSDK

final class NetworkTimingBreakdownTests: XCTestCase {

    func testPhasesFollowTheRequestOrderAndShareTheScaleOfTheDurationFeltByTheApp() {
        let breakdown = NetworkTimingBreakdown(timing: makeTiming())

        XCTAssertEqual(breakdown.phaseDurations.map(\.phase), NetworkTimingPhase.allCases)
        XCTAssertEqual(breakdown.waitingDurationMs, 27)
        XCTAssertEqual(breakdown.scaleDurationMs, 151)
        XCTAssertEqual(breakdown.share(ofMilliseconds: 151), 1)
    }

    func testTheDominantPhaseIsExplainedForThisRequest() {
        let breakdown = NetworkTimingBreakdown(timing: makeTiming(serverWaitMs: 80, networkDurationMs: 148))

        XCTAssertTrue(breakdown.observations.contains { $0.hasPrefix("Server wait takes 54% of the network time (80 ms).") })
    }

    func testANewSecureConnectionAndAppWaitingAreExplained() {
        let observations = NetworkTimingBreakdown(timing: makeTiming()).observations

        XCTAssertTrue(observations.contains { $0.hasPrefix("A new secure connection was opened") })
        XCTAssertTrue(observations.contains { $0.hasPrefix("Your app felt 27 ms more than the network") })
    }

    func testClockTimingShowsOnlyTheDurationFeltByTheApp() {
        let breakdown = NetworkTimingBreakdown(timing: NetworkTiming(
            source: .clock,
            networkDurationMs: nil,
            appPerceivedDurationMs: 90,
            phases: nil,
            redirectCount: 0,
            isServedFromCache: false,
            networkProtocol: nil,
            isConnectionReused: nil,
            responseBytesReceived: nil,
            deliveringURLProtocolName: nil
        ))

        XCTAssertFalse(breakdown.isMeasuredByIOS)
        XCTAssertNil(breakdown.waitingDurationMs)
        XCTAssertTrue(breakdown.phaseDurations.isEmpty)
        XCTAssertEqual(breakdown.observations, ["iOS gave no measurements for this request, so only the duration felt by your app is shown."])
    }

    func testReportRowsKeepThePhaseTitlesAndConnectionFacts() {
        let rows = NetworkTimingRowsBuilder.makeRows(for: makeTiming())

        XCTAssertEqual(rows.map(\.title), [
            "Source", "Network", "App perceived",
            "DNS lookup", "Connection", "TLS handshake", "Request sent", "Server wait", "Download",
            "Protocol", "Reused connection", "Served from cache", "Bytes received"
        ])
    }

    func testExtremeDurationsOfAnImportedSessionAreBounded() {
        let breakdown = NetworkTimingBreakdown(timing: makeTiming(serverWaitMs: .max, networkDurationMs: 1))

        XCTAssertGreaterThan(breakdown.scaleDurationMs, 0)
        XCTAssertLessThan(breakdown.scaleDurationMs, .max)
        XCTAssertNotNil(NetworkTimingBreakdown(timing: makeTiming(networkDurationMs: .min)).waitingDurationMs)
    }

    private func makeTiming(serverWaitMs: Int = 56, networkDurationMs: Int = 124) -> NetworkTiming {
        NetworkTiming(
            source: .systemMetrics,
            networkDurationMs: networkDurationMs,
            appPerceivedDurationMs: 151,
            phases: NetworkTiming.Phases(
                domainLookupMs: 9,
                connectionMs: 18,
                secureConnectionMs: 27,
                requestSendMs: 2,
                serverWaitMs: serverWaitMs,
                downloadMs: 12
            ),
            redirectCount: 0,
            isServedFromCache: false,
            networkProtocol: "h2",
            isConnectionReused: false,
            responseBytesReceived: 18_000,
            deliveringURLProtocolName: nil
        )
    }
}
