import UIKit

struct DiagnosticFloatingButtonStyle {
    let backgroundColor: UIColor
    let backgroundGradientColors: [UIColor]
    let tintColor: UIColor
    let opacity: CGFloat
    let borderColor: UIColor?
    let borderWidth: CGFloat
    let systemImageName: String
    let accessibilityLabel: String
    let showsReplayDot: Bool
    let pulsesWhileReplaying: Bool
    let canBeHiddenByDragging: Bool

    init(presence: DiagnosticFloatingButtonPresence, configuration: DiagnosticConfiguration) {
        switch presence {
        case .always:
            backgroundColor = configuration.floatingButtonColor
            backgroundGradientColors = []
            tintColor = configuration.floatingButtonTintColor
            opacity = configuration.floatingButtonOpacity
            borderColor = nil
            borderWidth = 0
            systemImageName = configuration.floatingButtonSystemImageName
            accessibilityLabel = "Open diagnostics"
            showsReplayDot = true
            pulsesWhileReplaying = false
            canBeHiddenByDragging = configuration.triggers.contains(.shake)
        case .whileReplaying:
            backgroundColor = .black
            backgroundGradientColors = [UIColor(white: 0.30, alpha: 1), UIColor(white: 0.06, alpha: 1)]
            tintColor = .white
            opacity = 1
            borderColor = .systemRed
            borderWidth = 2
            systemImageName = "play.rectangle.on.rectangle.fill"
            accessibilityLabel = "Replay is on. Open diagnostics"
            showsReplayDot = false
            pulsesWhileReplaying = true
            canBeHiddenByDragging = false
        }
    }
}
