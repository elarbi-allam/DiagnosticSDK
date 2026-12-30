import Foundation

enum ScreenshotNotesFormatter {
    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    static func text(for screenshots: [CapturedScreenshot]) -> String? {
        let entries = screenshots.compactMap { screenshot in
            screenshot.note.map { note in
                "\(screenshot.fileURL.lastPathComponent)\n\(timeFormatter.string(from: screenshot.capturedAt)) · \(screenshot.title)\n\(note)\n"
            }
        }
        return entries.isEmpty ? nil : entries.joined(separator: "\n")
    }
}
