import Combine
import Foundation

@MainActor
final class ScreenshotCaptureActivation: ObservableObject {
    static let shared = ScreenshotCaptureActivation(library: .shared)

    private static let isActiveDefaultsKey = "com.diagnosticsdk.screenshots.isActive"

    @Published private(set) var isActive: Bool

    private let library: ScreenshotLibrary
    private let archiveWriter: SessionArchiveWriter
    private let userDefaults: UserDefaults

    init(library: ScreenshotLibrary, archiveWriter: SessionArchiveWriter = SessionArchiveWriter(), userDefaults: UserDefaults = .standard) {
        self.library = library
        self.archiveWriter = archiveWriter
        self.userDefaults = userDefaults
        self.isActive = userDefaults.object(forKey: Self.isActiveDefaultsKey) as? Bool ?? true
    }

    func activate() {
        update(isActive: true)
    }

    func deactivate() async throws {
        try await library.deleteAll()
        try archiveWriter.deleteArchives()
        update(isActive: false)
    }

    private func update(isActive: Bool) {
        self.isActive = isActive
        userDefaults.set(isActive, forKey: Self.isActiveDefaultsKey)
    }
}
