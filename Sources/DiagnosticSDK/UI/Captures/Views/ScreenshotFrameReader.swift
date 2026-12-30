import SwiftUI

struct ScreenshotFramesPreferenceKey: PreferenceKey {
    static let defaultValue: [CapturedScreenshot.ID: CGRect] = [:]

    static func reduce(value: inout [CapturedScreenshot.ID: CGRect], nextValue: () -> [CapturedScreenshot.ID: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

struct ScreenshotFrameReader: View {
    static let coordinateSpace = "screenshotSections"

    let screenshotID: CapturedScreenshot.ID
    let isEnabled: Bool

    var body: some View {
        if isEnabled {
            GeometryReader { geometry in
                Color.clear.preference(
                    key: ScreenshotFramesPreferenceKey.self,
                    value: [screenshotID: geometry.frame(in: .named(Self.coordinateSpace))]
                )
            }
        }
    }
}
