import Foundation

struct ScreenshotButtonPositionStore {
    private static let edgeDefaultsKey = "com.diagnosticsdk.screenshotButton.edge"
    private static let verticalRatioDefaultsKey = "com.diagnosticsdk.screenshotButton.verticalRatio"

    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    func load() -> DiagnosticScreenshotButtonPosition? {
        guard let edge = userDefaults.string(forKey: Self.edgeDefaultsKey).flatMap(DiagnosticScreenshotButtonPosition.Edge.init),
              let verticalRatio = userDefaults.object(forKey: Self.verticalRatioDefaultsKey) as? Double else { return nil }
        return DiagnosticScreenshotButtonPosition(edge: edge, verticalRatio: min(max(verticalRatio, 0), 1))
    }

    func save(_ position: DiagnosticScreenshotButtonPosition) {
        userDefaults.set(position.edge.rawValue, forKey: Self.edgeDefaultsKey)
        userDefaults.set(position.verticalRatio, forKey: Self.verticalRatioDefaultsKey)
    }
}
