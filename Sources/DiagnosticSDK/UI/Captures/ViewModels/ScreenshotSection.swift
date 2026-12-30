import Foundation

struct ScreenshotSection: Identifiable, Equatable {
    let title: String
    let screenshots: [CapturedScreenshot]

    var id: String { title }

    var screenshotIDs: Set<CapturedScreenshot.ID> { Set(screenshots.map(\.id)) }

    var onlyScreenshot: CapturedScreenshot? {
        screenshots.count == 1 ? screenshots.first : nil
    }

    var summary: String? {
        guard screenshots.count > 1,
              let latestDate = screenshots.first?.capturedAt,
              let earliestDate = screenshots.last?.capturedAt,
              earliestDate <= latestDate else { return nil }
        let period = (earliestDate..<latestDate).formatted(.interval.hour().minute())
        return "\(screenshots.count) screenshots · \(period)"
    }

    static func sections(of screenshots: [CapturedScreenshot]) -> [ScreenshotSection] {
        let screenshotsByTitle = Dictionary(grouping: screenshots, by: \.title)
        var listedTitles: Set<String> = []
        return screenshots
            .map(\.title)
            .filter { listedTitles.insert($0).inserted }
            .map { ScreenshotSection(title: $0, screenshots: screenshotsByTitle[$0] ?? []) }
    }
}
