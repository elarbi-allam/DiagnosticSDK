import UIKit

struct DiagnosticScreenshotButtonPosition: Equatable {
    enum Edge: String {
        case left
        case right
    }

    static let initial = DiagnosticScreenshotButtonPosition(edge: .right, verticalRatio: 0.5)

    let edge: Edge
    let verticalRatio: Double
}

struct DiagnosticScreenshotButtonPlacement {
    private static let diameterRatio: CGFloat = 0.8
    private static let minimumDiameter: CGFloat = 44
    private static let margin: CGFloat = 16

    static func diameter(besideFloatingButtonOf floatingButtonDiameter: CGFloat) -> CGFloat {
        max((floatingButtonDiameter * diameterRatio).rounded(), minimumDiameter)
    }

    private let allowedCenters: CGRect

    init(diameter: CGFloat, bounds: CGRect, safeAreaInsets: UIEdgeInsets) {
        let inset = Self.margin + diameter / 2
        let safeBounds = bounds.inset(by: safeAreaInsets)
        allowedCenters = CGRect(
            x: safeBounds.minX + inset,
            y: safeBounds.minY + inset,
            width: max(safeBounds.width - inset * 2, 0),
            height: max(safeBounds.height - inset * 2, 0)
        )
    }

    func center(at position: DiagnosticScreenshotButtonPosition) -> CGPoint {
        CGPoint(
            x: position.edge == .left ? allowedCenters.minX : allowedCenters.maxX,
            y: allowedCenters.minY + allowedCenters.height * position.verticalRatio
        )
    }

    func clampedCenter(_ center: CGPoint) -> CGPoint {
        CGPoint(
            x: min(max(center.x, allowedCenters.minX), allowedCenters.maxX),
            y: min(max(center.y, allowedCenters.minY), allowedCenters.maxY)
        )
    }

    func position(nearestTo center: CGPoint) -> DiagnosticScreenshotButtonPosition {
        let clampedCenter = clampedCenter(center)
        return DiagnosticScreenshotButtonPosition(
            edge: clampedCenter.x < allowedCenters.midX ? .left : .right,
            verticalRatio: allowedCenters.height > 0 ? (clampedCenter.y - allowedCenters.minY) / allowedCenters.height : 0
        )
    }
}
