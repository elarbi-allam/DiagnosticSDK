import Foundation

struct SessionArchiveWriter {
    private static let screenshotsDirectoryName = "Screenshots"
    private static let notesFileName = "Notes.txt"
    private static let defaultArchivesDirectory = FileManager.default.temporaryDirectory
        .appendingPathComponent("DiagnosticSDK/Archives", isDirectory: true)

    private let archivesDirectory: URL

    init(archivesDirectory: URL? = nil) {
        self.archivesDirectory = archivesDirectory ?? Self.defaultArchivesDirectory
    }

    func writeArchive(
        named archiveName: String,
        screenshots: [CapturedScreenshot],
        reportingTo progress: Progress,
        writingDocuments writeDocuments: (URL) throws -> Void
    ) throws -> URL {
        try deleteArchives()
        let documentsDirectory = archivesDirectory.appendingPathComponent(archiveName, isDirectory: true)
        try FileManager.default.createDirectory(at: documentsDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: documentsDirectory) }
        try writeDocuments(documentsDirectory)

        let archiveURL = archivesDirectory.appendingPathComponent(archiveName).appendingPathExtension("zip")
        do {
            try writeZipFile(at: archiveURL, documentsDirectory: documentsDirectory, screenshots: screenshots, reportingTo: progress)
        } catch {
            try? FileManager.default.removeItem(at: archiveURL)
            throw error
        }
        return archiveURL
    }

    func deleteArchives() throws {
        guard FileManager.default.fileExists(atPath: archivesDirectory.path) else { return }
        try FileManager.default.removeItem(at: archivesDirectory)
    }

    private func writeZipFile(
        at archiveURL: URL,
        documentsDirectory: URL,
        screenshots: [CapturedScreenshot],
        reportingTo progress: Progress
    ) throws {
        let archiveName = documentsDirectory.lastPathComponent
        let screenshotsPath = "\(archiveName)/\(Self.screenshotsDirectoryName)"
        let zipFileWriter = try ZipFileWriter(creatingFileAt: archiveURL)
        let documentURLs = try FileManager.default.contentsOfDirectory(at: documentsDirectory, includingPropertiesForKeys: nil)
        for documentURL in documentURLs {
            try progress.throwIfCancelled()
            try zipFileWriter.addFile(
                at: documentURL,
                path: "\(archiveName)/\(documentURL.lastPathComponent)",
                compression: .deflated
            )
        }
        for screenshot in screenshots {
            try zipFileWriter.addFile(
                at: screenshot.fileURL,
                path: "\(screenshotsPath)/\(screenshot.fileURL.lastPathComponent)",
                compression: .stored
            )
            try progress.completeStep()
        }
        if let notes = ScreenshotNotesFormatter.text(for: screenshots) {
            try zipFileWriter.addFile(
                containing: Data(notes.utf8),
                modifiedAt: Date(),
                path: "\(screenshotsPath)/\(Self.notesFileName)",
                compression: .deflated
            )
        }
        try zipFileWriter.finish()
    }
}
