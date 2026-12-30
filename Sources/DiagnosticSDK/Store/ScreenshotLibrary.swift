import Combine
import UIKit

@MainActor
final class ScreenshotLibrary: ObservableObject {
    static let shared = ScreenshotLibrary(
        fileStore: ScreenshotFileStore(sessionID: DiagnosticSessionStore.shared.currentSessionID)
    )

    @Published private(set) var screenshots: [CapturedScreenshot] = []

    private let fileStore: ScreenshotFileStore

    init(fileStore: ScreenshotFileStore) {
        self.fileStore = fileStore
    }

    func deleteEndedSessions() async {
        do {
            try await fileStore.deleteEndedSessions()
        } catch {
            print("❌ [DiagnosticSDK] Screenshots of ended sessions could not be deleted: \(error.localizedDescription)")
        }
    }

    func refresh() async {
        guard let storedScreenshots = try? await fileStore.loadScreenshots() else { return }
        let knownScreenshots = Dictionary(uniqueKeysWithValues: screenshots.map { ($0.id, $0) })
        let refreshedScreenshots = storedScreenshots.map { $0.keepingDetails(of: knownScreenshots[$0.id]) }
        guard refreshedScreenshots != screenshots else { return }
        screenshots = refreshedScreenshots
    }

    func add(_ image: UIImage, capturedAt: Date, trackedScreenName: String?) async throws -> CapturedScreenshot {
        let screenshot = try await fileStore.save(image, capturedAt: capturedAt, trackedScreenName: trackedScreenName)
        if !screenshots.contains(where: { $0.id == screenshot.id }) {
            screenshots.insert(screenshot, at: 0)
        }
        return screenshot
    }

    func replaceImage(of screenshot: CapturedScreenshot, with image: UIImage) async throws {
        let replacedScreenshot = try await fileStore.replaceImage(of: screenshot, with: image)
        updateScreenshot(withID: screenshot.id) { $0 = replacedScreenshot.keepingDetails(of: $0) }
    }

    func setNote(_ note: String, forScreenshotWithID id: CapturedScreenshot.ID) {
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        updateScreenshot(withID: id) { screenshot in
            let updatedNote = trimmedNote.isEmpty ? nil : trimmedNote
            guard screenshot.note != updatedNote else { return }
            screenshot.note = updatedNote
            screenshot.isShared = false
        }
    }

    func markAsShared(_ sharedScreenshots: [CapturedScreenshot]) {
        let sharedIDs = Set(sharedScreenshots.map(\.id))
        screenshots = screenshots.map { screenshot in
            guard sharedIDs.contains(screenshot.id) else { return screenshot }
            var sharedScreenshot = screenshot
            sharedScreenshot.isShared = true
            return sharedScreenshot
        }
    }

    func delete(_ deletedScreenshots: [CapturedScreenshot]) async throws {
        do {
            try await fileStore.delete(deletedScreenshots)
        } catch {
            await refresh()
            throw error
        }
        let deletedIDs = Set(deletedScreenshots.map(\.id))
        screenshots.removeAll { deletedIDs.contains($0.id) }
    }

    func deleteAll() async throws {
        do {
            try await fileStore.deleteAll()
        } catch {
            await refresh()
            throw error
        }
        screenshots = []
    }

    private func updateScreenshot(withID id: CapturedScreenshot.ID, _ update: (inout CapturedScreenshot) -> Void) {
        guard let index = screenshots.firstIndex(where: { $0.id == id }) else { return }
        update(&screenshots[index])
    }
}
