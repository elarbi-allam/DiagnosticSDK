import Foundation

struct DiagnosticFloatingButtonHidingPolicy: Equatable {
    static let replayReminderDelay: TimeInterval = 10

    let canBeHiddenOutsideReplay: Bool

    init(style: DiagnosticFloatingButtonStyle) {
        canBeHiddenOutsideReplay = style.canBeHiddenByDragging
    }

    func canBeHidden(isReplaySessionRunning: Bool) -> Bool {
        isReplaySessionRunning || canBeHiddenOutsideReplay
    }

    func hint(isReplaySessionRunning: Bool) -> String {
        isReplaySessionRunning
            ? "Back in \(Int(Self.replayReminderDelay)) s to remind you that replay is on"
            : "Shake the phone to bring it back"
    }

    func revealDelay(isReplaySessionRunning: Bool) -> TimeInterval? {
        isReplaySessionRunning ? Self.replayReminderDelay : nil
    }
}
