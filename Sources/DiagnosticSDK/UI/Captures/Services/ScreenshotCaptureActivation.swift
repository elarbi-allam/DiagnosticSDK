import Combine
import Foundation

@MainActor
final class ScreenshotCaptureActivation: ObservableObject {
    static let shared = ScreenshotCaptureActivation(library: .shared)

    @Published private(set) var isActive = false

    private let library: ScreenshotLibrary
    private let archiveWriter: SessionArchiveWriter

    init(library: ScreenshotLibrary, archiveWriter: SessionArchiveWriter = SessionArchiveWriter()) {
        self.library = library
        self.archiveWriter = archiveWriter
    }

    func activate() {
        isActive = true
    }

    func deactivate() async throws {
        try await library.deleteAll()
        try archiveWriter.deleteArchives()
        isActive = false
    }
}
