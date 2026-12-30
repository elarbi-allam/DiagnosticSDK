import Foundation

enum ScreenshotAction: CaseIterable {
    case open
    case editNote
    case annotate
    case share
    case delete
}

struct ScreenshotActionRequest: Equatable {
    let id = UUID()
    let screenshotID: CapturedScreenshot.ID
    let action: ScreenshotAction
}
