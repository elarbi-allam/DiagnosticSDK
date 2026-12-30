import Foundation

struct ScreenshotFileName: Equatable {
    static let fileExtension = "jpg"

    private static let prefix = "Screenshot"
    private static let separator: Character = "_"
    private static let maximumScreenNameLength = 60
    private static let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss-SSS"
        return formatter
    }()

    let capturedAt: Date
    let screenName: String?

    var text: String {
        let components = [Self.prefix, Self.timestampFormatter.string(from: capturedAt), screenName].compactMap { $0 }
        return components.joined(separator: String(Self.separator)) + ".\(Self.fileExtension)"
    }

    init(capturedAt: Date, trackedScreenName: String?) {
        self.capturedAt = capturedAt
        self.screenName = trackedScreenName.flatMap(Self.readableScreenName)
    }

    init?(text: String) {
        let fileName = text as NSString
        guard fileName.pathExtension == Self.fileExtension else { return nil }
        let components = fileName.deletingPathExtension.split(separator: Self.separator, maxSplits: 3).map(String.init)
        guard components.count >= 3,
              components[0] == Self.prefix,
              let capturedAt = Self.timestampFormatter.date(from: "\(components[1])\(Self.separator)\(components[2])") else { return nil }
        self.capturedAt = capturedAt
        self.screenName = components.count > 3 ? components[3] : nil
    }

    private static func readableScreenName(_ trackedScreenName: String) -> String? {
        let unqualifiedName = trackedScreenName.split(separator: ".").last ?? ""
        let fileSafeName = unqualifiedName.filter { $0.isLetter || $0.isNumber || $0 == separator || $0 == "-" }
        return fileSafeName.isEmpty ? nil : String(fileSafeName.prefix(maximumScreenNameLength))
    }
}
