import Combine
import UIKit

struct ScreenshotShareItem: Identifiable {
    let id = UUID()
    let screenshots: [CapturedScreenshot]

    var fileURLs: [URL] { screenshots.map(\.fileURL) }
}

struct CapturesFailure {
    let title: String
    let message: String
}

struct ScreenshotViewerItem: Identifiable {
    let id = UUID()
    let screenshots: [CapturedScreenshot]
    let initialIndex: Int
}

@MainActor
final class CapturesViewModel: ObservableObject {
    private static let arrangementDefaultsKey = "com.diagnosticsdk.screenshots.arrangement"

    @Published var arrangement: ScreenshotArrangement {
        didSet { userDefaults.set(arrangement.rawValue, forKey: Self.arrangementDefaultsKey) }
    }
    @Published private(set) var sections: [ScreenshotSection] = []
    @Published private(set) var hasLoadedScreenshots = false
    @Published private(set) var isSelecting = false
    @Published private(set) var selectedIDs: Set<CapturedScreenshot.ID> = []
    @Published private(set) var expandedSectionIDs: Set<ScreenshotSection.ID> = []
    @Published private(set) var pendingDeletion: [CapturedScreenshot] = []
    @Published private(set) var isCaptureActive = true
    @Published var isDeactivationConfirmationPresented = false
    @Published var archiveRequest: SessionArchiveRequest?
    @Published var shareItem: ScreenshotShareItem?
    @Published var viewerItem: ScreenshotViewerItem?
    @Published var noteTarget: CapturedScreenshot?
    @Published var annotationTarget: CapturedScreenshot?
    @Published var failure: CapturesFailure?

    private let library: ScreenshotLibrary
    private let activation: ScreenshotCaptureActivation
    private let userDefaults: UserDefaults
    private var screenshotsByTime: [CapturedScreenshot] = []
    private var actionRequest: ScreenshotActionRequest?
    private var slideSelection: ScreenshotSlideSelection?
    private var screenshotsCancellable: AnyCancellable?
    private var pendingDeletionTask: Task<Void, Never>?

    init(
        library: ScreenshotLibrary,
        activation: ScreenshotCaptureActivation,
        actionRequest: ScreenshotActionRequest? = nil,
        userDefaults: UserDefaults = .standard
    ) {
        self.library = library
        self.activation = activation
        self.actionRequest = actionRequest
        self.userDefaults = userDefaults
        arrangement = userDefaults.string(forKey: Self.arrangementDefaultsKey)
            .flatMap(ScreenshotArrangement.init) ?? .byScreen
        screenshotsCancellable = library.$screenshots
            .combineLatest($pendingDeletion)
            .map { screenshots, pendingDeletion in
                let pendingIDs = Set(pendingDeletion.map(\.id))
                return screenshots.filter { !pendingIDs.contains($0.id) }
            }
            .removeDuplicates()
            .sink { [weak self] screenshots in
                self?.screenshotsByTime = screenshots
                self?.sections = ScreenshotSection.sections(of: screenshots)
            }
        activation.$isActive.assign(to: &$isCaptureActive)
    }

    var visibleScreenshots: [CapturedScreenshot] {
        switch arrangement {
        case .byScreen: return sections.flatMap(\.screenshots)
        case .byTime: return screenshotsByTime
        }
    }

    var selectedScreenshots: [CapturedScreenshot] {
        visibleScreenshots.filter { selectedIDs.contains($0.id) }
    }

    var isEverythingSelected: Bool {
        selectedScreenshots.count == visibleScreenshots.count
    }

    var summary: String {
        let screenshots = visibleScreenshots
        let byteCount = screenshots.reduce(into: Int64(0)) { $0 += $1.byteCount }
        let formattedByteCount = ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)
        return [Self.countTitle(screenshots.count), formattedByteCount, unsharedCountText]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    var deactivationMessage: String {
        let deletedCountText = "\(Self.countTitle(visibleScreenshots.count)) will be deleted"
        return "\([deletedCountText, unsharedCountText].compactMap { $0 }.joined(separator: ", "))."
    }

    var deletionMessage: String {
        "\(Self.countTitle(pendingDeletion.count)) deleted"
    }

    func load() async {
        await library.refresh()
        hasLoadedScreenshots = true
        performRequestedAction()
    }

    func receive(_ request: ScreenshotActionRequest?) {
        guard let request else { return }
        actionRequest = request
        guard hasLoadedScreenshots else { return }
        endSelection()
        performRequestedAction()
    }

    func isExpanded(_ section: ScreenshotSection) -> Bool {
        isSelecting || expandedSectionIDs.contains(section.id)
    }

    func toggleExpansion(of section: ScreenshotSection) {
        if expandedSectionIDs.remove(section.id) == nil {
            expandedSectionIDs.insert(section.id)
        }
    }

    func handleTap(on screenshot: CapturedScreenshot) {
        if isSelecting {
            toggleSelection(of: screenshot)
        } else {
            open(screenshot)
        }
    }

    func perform(_ action: ScreenshotAction, on screenshot: CapturedScreenshot) {
        switch action {
        case .open: open(screenshot)
        case .editNote: noteTarget = screenshot
        case .annotate: annotationTarget = screenshot
        case .share: share([screenshot])
        case .delete: delete([screenshot])
        }
    }

    func saveNote(_ note: String, on screenshot: CapturedScreenshot) {
        library.setNote(note, forScreenshotWithID: screenshot.id)
    }

    func saveAnnotatedImage(_ image: UIImage, of screenshot: CapturedScreenshot) {
        Task {
            do {
                try await library.replaceImage(of: screenshot, with: image)
            } catch {
                failure = CapturesFailure(title: "Annotation not saved", message: error.localizedDescription)
            }
        }
    }

    func reloadEditedScreenshots() {
        Task { await library.refresh() }
    }

    func setCaptureActive(_ isActive: Bool) {
        if isActive {
            activation.activate()
        } else if visibleScreenshots.isEmpty {
            deactivateCapture()
        } else {
            isDeactivationConfirmationPresented = true
        }
    }

    func deactivateCapture() {
        cancelPendingDeletionTask()
        endSelection()
        Task {
            do {
                try await activation.deactivate()
            } catch {
                failure = CapturesFailure(title: "Delete failed", message: error.localizedDescription)
            }
            pendingDeletion = []
        }
    }

    func beginSelection() {
        isSelecting = true
    }

    func beginSelection(of section: ScreenshotSection) {
        isSelecting = true
        selectedIDs = section.screenshotIDs
    }

    func endSelection() {
        isSelecting = false
        slideSelection = nil
        selectedIDs = []
    }

    func toggleSelectAll() {
        selectedIDs = isEverythingSelected ? [] : Set(visibleScreenshots.map(\.id))
    }

    func isSelected(_ screenshot: CapturedScreenshot) -> Bool {
        selectedIDs.contains(screenshot.id)
    }

    func isSelected(_ section: ScreenshotSection) -> Bool {
        section.screenshotIDs.isSubset(of: selectedIDs)
    }

    func toggleSelection(of section: ScreenshotSection) {
        if isSelected(section) {
            selectedIDs.subtract(section.screenshotIDs)
        } else {
            selectedIDs.formUnion(section.screenshotIDs)
        }
    }

    func beginSlideSelection(at screenshotID: CapturedScreenshot.ID) {
        slideSelection = ScreenshotSlideSelection(
            startingAt: screenshotID,
            orderedIDs: visibleScreenshots.map(\.id),
            initialSelection: selectedIDs
        )
        extendSlideSelection(to: screenshotID)
    }

    func extendSlideSelection(to screenshotID: CapturedScreenshot.ID) {
        guard let selection = slideSelection?.selection(reaching: screenshotID), selection != selectedIDs else { return }
        selectedIDs = selection
    }

    func endSlideSelection() {
        slideSelection = nil
    }

    func share(_ screenshots: [CapturedScreenshot]) {
        guard !screenshots.isEmpty else { return }
        shareItem = ScreenshotShareItem(screenshots: screenshots)
    }

    func markAsShared(_ item: ScreenshotShareItem) {
        library.markAsShared(item.screenshots)
    }

    func shareSelection() {
        share(selectedScreenshots)
    }

    func shareArchive() {
        commitPendingDeletion()
        archiveRequest = isSelecting
            ? SessionArchiveRequest(selectedScreenshotIDs: Set(selectedScreenshots.map(\.id)))
            : .withEveryScreenshot
    }

    func delete(_ screenshots: [CapturedScreenshot]) {
        guard !screenshots.isEmpty else { return }
        commitPendingDeletion()
        pendingDeletion = screenshots
        endSelection()
        pendingDeletionTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: DiagnosticUndoToast.undoWindowNanoseconds)
            guard !Task.isCancelled else { return }
            self?.commitPendingDeletion()
        }
    }

    func deleteSelection() {
        delete(selectedScreenshots)
    }

    func undoDeletion() {
        cancelPendingDeletionTask()
        pendingDeletion = []
    }

    func commitPendingDeletion() {
        guard !pendingDeletion.isEmpty else { return }
        cancelPendingDeletionTask()
        let deletedScreenshots = pendingDeletion
        Task {
            do {
                try await library.delete(deletedScreenshots)
            } catch {
                failure = CapturesFailure(title: "Delete failed", message: error.localizedDescription)
            }
            if pendingDeletion == deletedScreenshots {
                pendingDeletion = []
            }
        }
    }

    private func cancelPendingDeletionTask() {
        pendingDeletionTask?.cancel()
        pendingDeletionTask = nil
    }

    private func toggleSelection(of screenshot: CapturedScreenshot) {
        if selectedIDs.remove(screenshot.id) == nil {
            selectedIDs.insert(screenshot.id)
        }
    }

    private func open(_ screenshot: CapturedScreenshot) {
        let screenshots = visibleScreenshots
        guard let initialIndex = screenshots.firstIndex(where: { $0.id == screenshot.id }) else { return }
        viewerItem = ScreenshotViewerItem(screenshots: screenshots, initialIndex: initialIndex)
    }

    private func performRequestedAction() {
        guard let request = actionRequest else { return }
        actionRequest = nil
        guard let requestedScreenshot = visibleScreenshots.first(where: { $0.id == request.screenshotID }) else { return }
        perform(request.action, on: requestedScreenshot)
    }

    private var unsharedCountText: String? {
        let unsharedCount = visibleScreenshots.filter { !$0.isShared }.count
        return unsharedCount == 0 ? nil : "\(unsharedCount) not shared yet"
    }

    private static func countTitle(_ count: Int) -> String {
        count == 1 ? "1 screenshot" : "\(count) screenshots"
    }
}
