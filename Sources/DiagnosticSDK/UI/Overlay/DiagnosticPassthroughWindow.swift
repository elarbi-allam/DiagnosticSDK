import UIKit

final class DiagnosticPassthroughWindow: UIWindow, DiagnosticOverlayWindow {

    var interactiveFrame: CGRect = .zero

    override var canBecomeKey: Bool {
        false
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard !isHidden, rootViewController?.view.isHidden == false, !interactiveFrame.isEmpty else { return false }
        return interactiveFrame.contains(point)
    }
}
