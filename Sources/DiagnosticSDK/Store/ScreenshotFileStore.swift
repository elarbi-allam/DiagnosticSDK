import UIKit

actor ScreenshotFileStore {
    private static let compressionQuality: CGFloat = 0.9
    private static let resourceKeys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]

    private let rootDirectory: URL
    private let sessionDirectory: URL

    init(rootDirectory: URL = ScreenshotFileStore.defaultRootDirectory, sessionID: String) {
        self.rootDirectory = rootDirectory
        self.sessionDirectory = rootDirectory.appendingPathComponent(sessionID, isDirectory: true)
    }

    func deleteEndedSessions() throws {
        guard FileManager.default.fileExists(atPath: rootDirectory.path) else { return }
        let storedItems = try FileManager.default.contentsOfDirectory(at: rootDirectory, includingPropertiesForKeys: nil)
        for storedItem in storedItems where storedItem.lastPathComponent != sessionDirectory.lastPathComponent {
            try FileManager.default.removeItem(at: storedItem)
        }
    }

    func loadScreenshots() throws -> [CapturedScreenshot] {
        guard FileManager.default.fileExists(atPath: sessionDirectory.path) else { return [] }
        return try FileManager.default
            .contentsOfDirectory(at: sessionDirectory, includingPropertiesForKeys: Array(Self.resourceKeys), options: .skipsHiddenFiles)
            .compactMap(makeScreenshot(at:))
            .sorted { $0.capturedAt > $1.capturedAt }
    }

    func save(_ image: UIImage, capturedAt: Date, trackedScreenName: String?) throws -> CapturedScreenshot {
        try createSessionDirectoryIfNeeded()
        let fileName = ScreenshotFileName(capturedAt: capturedAt, trackedScreenName: trackedScreenName).text
        return try write(image, to: sessionDirectory.appendingPathComponent(fileName))
    }

    func replaceImage(of screenshot: CapturedScreenshot, with image: UIImage) throws -> CapturedScreenshot {
        try write(image, to: screenshot.fileURL)
    }

    func delete(_ screenshots: [CapturedScreenshot]) throws {
        for screenshot in screenshots where FileManager.default.fileExists(atPath: screenshot.fileURL.path) {
            try FileManager.default.removeItem(at: screenshot.fileURL)
        }
    }

    func deleteAll() throws {
        guard FileManager.default.fileExists(atPath: rootDirectory.path) else { return }
        try FileManager.default.removeItem(at: rootDirectory)
    }

    private func write(_ image: UIImage, to fileURL: URL) throws -> CapturedScreenshot {
        guard let imageData = image.jpegData(compressionQuality: Self.compressionQuality) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try imageData.write(to: fileURL, options: .atomic)
        guard let screenshot = try makeScreenshot(at: fileURL) else {
            throw CocoaError(.fileReadUnknown)
        }
        return screenshot
    }

    private func makeScreenshot(at fileURL: URL) throws -> CapturedScreenshot? {
        guard let fileName = ScreenshotFileName(text: fileURL.lastPathComponent) else { return nil }
        var uncachedFileURL = fileURL
        uncachedFileURL.removeAllCachedResourceValues()
        let resourceValues = try uncachedFileURL.resourceValues(forKeys: Self.resourceKeys)
        return CapturedScreenshot(
            fileURL: fileURL,
            capturedAt: fileName.capturedAt,
            screenName: fileName.screenName,
            byteCount: Int64(resourceValues.fileSize ?? 0),
            contentModifiedAt: resourceValues.contentModificationDate ?? fileName.capturedAt
        )
    }

    private func createSessionDirectoryIfNeeded() throws {
        guard !FileManager.default.fileExists(atPath: sessionDirectory.path) else { return }
        try FileManager.default.createDirectory(at: sessionDirectory, withIntermediateDirectories: true)
        var backupExcludedDirectory = rootDirectory
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try backupExcludedDirectory.setResourceValues(resourceValues)
    }
}

extension ScreenshotFileStore {
    static let defaultRootDirectory = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("DiagnosticSDK/Screenshots", isDirectory: true)
}
