import Foundation

struct CapturedScreenshot: Identifiable, Equatable, Sendable {
    let fileURL: URL
    let capturedAt: Date
    let screenName: String?
    let byteCount: Int64
    let contentModifiedAt: Date
    var note: String?
    var isShared = false

    var id: String { fileURL.lastPathComponent }

    var title: String {
        screenName.map(ScreenNameFormatter.readableName) ?? "Screenshot"
    }

    func keepingDetails(of previousVersion: CapturedScreenshot?) -> CapturedScreenshot {
        guard let previousVersion else { return self }
        var screenshot = self
        screenshot.note = previousVersion.note
        screenshot.isShared = previousVersion.isShared && previousVersion.contentModifiedAt == contentModifiedAt
        return screenshot
    }
}
