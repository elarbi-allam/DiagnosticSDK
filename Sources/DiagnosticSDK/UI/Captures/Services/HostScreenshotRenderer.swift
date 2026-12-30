import UIKit

@MainActor
enum HostScreenshotRenderer {

    static func renderForegroundScene() -> UIImage? {
        guard let windowScene = HostWindowCatalog.foregroundWindowScene() else { return nil }
        return render(HostWindowCatalog.hostWindows(in: windowScene), in: windowScene)
    }

    private static func render(_ hostWindows: [UIWindow], in windowScene: UIWindowScene) -> UIImage? {
        let sceneBounds = windowScene.coordinateSpace.bounds
        guard !hostWindows.isEmpty, !sceneBounds.isEmpty else { return nil }

        let format = UIGraphicsImageRendererFormat()
        format.scale = windowScene.screen.scale
        format.opaque = true
        format.preferredRange = .standard

        return UIGraphicsImageRenderer(bounds: sceneBounds, format: format).image { _ in
            for hostWindow in orderedBackToFront(hostWindows) {
                hostWindow.drawHierarchy(in: hostWindow.frame, afterScreenUpdates: false)
            }
        }
    }

    private static func orderedBackToFront(_ windows: [UIWindow]) -> [UIWindow] {
        windows.enumerated()
            .sorted { ($0.element.windowLevel.rawValue, $0.offset) < ($1.element.windowLevel.rawValue, $1.offset) }
            .map(\.element)
    }
}
