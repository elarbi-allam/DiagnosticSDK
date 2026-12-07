import XCTest
import UIKit
@testable import DiagnosticSDK

final class DiagnosticFloatingButtonStyleTests: XCTestCase {

    func testDashboardButtonCanBeHiddenOnlyWhenShakeStillOpensTheDashboard() {
        let withShake = DiagnosticFloatingButtonStyle(presence: .always, configuration: DiagnosticConfiguration(triggers: .all))
        let buttonOnly = DiagnosticFloatingButtonStyle(presence: .always, configuration: DiagnosticConfiguration(triggers: .floatingButton))

        XCTAssertTrue(withShake.canBeHiddenByDragging)
        XCTAssertFalse(buttonOnly.canBeHiddenByDragging)
    }

    func testReplayButtonUsesTheReplaySymbolAndIsHiddenOnlyDuringReplay() {
        let replayStyle = DiagnosticFloatingButtonStyle(presence: .whileReplaying, configuration: DiagnosticConfiguration(triggers: .shake))

        XCTAssertEqual(replayStyle.systemImageName, "memories")
        XCTAssertNotNil(UIImage(systemName: replayStyle.systemImageName))
        XCTAssertEqual(replayStyle.backgroundGradientColors.count, 2)
        XCTAssertTrue(replayStyle.pulsesWhileReplaying)
        XCTAssertFalse(replayStyle.showsReplayDot)
        XCTAssertFalse(replayStyle.canBeHiddenByDragging)
    }

    func testEveryButtonCanBeHiddenDuringReplayAndComesBackAfterTenSeconds() {
        let buttonOnlyPolicy = DiagnosticFloatingButtonHidingPolicy(
            style: DiagnosticFloatingButtonStyle(presence: .always, configuration: DiagnosticConfiguration(triggers: .floatingButton))
        )
        let replayOnlyPolicy = DiagnosticFloatingButtonHidingPolicy(
            style: DiagnosticFloatingButtonStyle(presence: .whileReplaying, configuration: DiagnosticConfiguration(triggers: .shake))
        )

        for policy in [buttonOnlyPolicy, replayOnlyPolicy] {
            XCTAssertTrue(policy.canBeHidden(isReplaySessionRunning: true))
            XCTAssertEqual(policy.revealDelay(isReplaySessionRunning: true), 10)
            XCTAssertEqual(policy.hint(isReplaySessionRunning: true), "Back in 10 s to remind you that replay is on")
        }
        XCTAssertFalse(buttonOnlyPolicy.canBeHidden(isReplaySessionRunning: false))
    }

    func testOutsideReplayTheButtonStaysHiddenUntilShakeBringsItBack() {
        let policy = DiagnosticFloatingButtonHidingPolicy(
            style: DiagnosticFloatingButtonStyle(presence: .always, configuration: DiagnosticConfiguration(triggers: .all))
        )

        XCTAssertTrue(policy.canBeHidden(isReplaySessionRunning: false))
        XCTAssertNil(policy.revealDelay(isReplaySessionRunning: false))
        XCTAssertEqual(policy.hint(isReplaySessionRunning: false), "Shake the phone to bring it back")
    }

    func testDashboardButtonKeepsTheIntegratorAppearance() {
        let configuration = DiagnosticConfiguration(floatingButtonColor: .systemTeal, floatingButtonSystemImageName: "ant.fill")
        let style = DiagnosticFloatingButtonStyle(presence: .always, configuration: configuration)

        XCTAssertEqual(style.backgroundColor, .systemTeal)
        XCTAssertEqual(style.systemImageName, "ant.fill")
        XCTAssertTrue(style.showsReplayDot)
        XCTAssertTrue(style.backgroundGradientColors.isEmpty)
    }
}
