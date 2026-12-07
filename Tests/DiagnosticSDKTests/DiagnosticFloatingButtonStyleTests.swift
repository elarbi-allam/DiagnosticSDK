import XCTest
@testable import DiagnosticSDK

final class DiagnosticFloatingButtonStyleTests: XCTestCase {

    func testDashboardButtonCanBeHiddenOnlyWhenShakeStillOpensTheDashboard() {
        let withShake = DiagnosticFloatingButtonStyle(presence: .always, configuration: DiagnosticConfiguration(triggers: .all))
        let buttonOnly = DiagnosticFloatingButtonStyle(presence: .always, configuration: DiagnosticConfiguration(triggers: .floatingButton))

        XCTAssertTrue(withShake.canBeHiddenByDragging)
        XCTAssertFalse(buttonOnly.canBeHiddenByDragging)
    }

    func testReplayButtonUsesThePlayStyleAndCannotBeHidden() {
        let replayStyle = DiagnosticFloatingButtonStyle(presence: .whileReplaying, configuration: DiagnosticConfiguration(triggers: .shake))

        XCTAssertEqual(replayStyle.systemImageName, "play.fill")
        XCTAssertEqual(replayStyle.backgroundGradientColors.count, 2)
        XCTAssertTrue(replayStyle.pulsesWhileReplaying)
        XCTAssertFalse(replayStyle.showsReplayDot)
        XCTAssertFalse(replayStyle.canBeHiddenByDragging)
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
