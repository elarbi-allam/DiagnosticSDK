import Combine
import Foundation

enum SessionArchiveFormat: String, CaseIterable, Identifiable {
    case sessionFile
    case htmlReport
    case textReport
    case encryptedSession

    var id: Self { self }

    var title: String {
        switch self {
        case .sessionFile: return "Session File"
        case .htmlReport: return "HTML Report"
        case .textReport: return "Text Report"
        case .encryptedSession: return "Encrypted Session"
        }
    }

    var explanation: String {
        switch self {
        case .sessionFile: return "JSON, to import and replay"
        case .htmlReport: return "Opens in any browser"
        case .textReport: return "Plain text, readable anywhere"
        case .encryptedSession: return "JSON protected by a password"
        }
    }

    var symbolName: String {
        switch self {
        case .sessionFile: return "curlybraces"
        case .htmlReport: return "safari"
        case .textReport: return "doc.plaintext"
        case .encryptedSession: return "lock.doc"
        }
    }
}

struct SessionArchiveRequest: Identifiable {
    let id = UUID()
    let selectedScreenshotIDs: Set<CapturedScreenshot.ID>?

    static var withEveryScreenshot: SessionArchiveRequest {
        SessionArchiveRequest(selectedScreenshotIDs: nil)
    }
}

struct SessionArchiveShareItem: Identifiable {
    let id = UUID()
    let url: URL
    let screenshots: [CapturedScreenshot]
}

@MainActor
final class SessionArchiveViewModel: ObservableObject {
    private static let selectedFormatsDefaultsKey = "com.diagnosticsdk.archive.formats"
    private static let defaultFormats: Set<SessionArchiveFormat> = [.sessionFile, .htmlReport]

    @Published private(set) var screenshots: [CapturedScreenshot] = []
    @Published private(set) var selectedFormats: Set<SessionArchiveFormat>
    @Published private(set) var exportStatus: SessionArchiveExportStatus?
    @Published var isPasswordPromptPresented = false
    @Published var shareItem: SessionArchiveShareItem?
    @Published var exportErrorMessage: String?
    @Published var viewerItem: ScreenshotViewerItem?
    @Published private var selectedScreenshotIDs: Set<CapturedScreenshot.ID>

    private let library: ScreenshotLibrary
    private let store: DiagnosticSessionStore
    private let userDefaults: UserDefaults
    private var runningExport: Progress?
    private var progressCancellable: AnyCancellable?

    init(
        request: SessionArchiveRequest,
        library: ScreenshotLibrary,
        store: DiagnosticSessionStore,
        userDefaults: UserDefaults = .standard
    ) {
        self.library = library
        self.store = store
        self.userDefaults = userDefaults
        selectedFormats = userDefaults.stringArray(forKey: Self.selectedFormatsDefaultsKey)
            .map { Set($0.compactMap(SessionArchiveFormat.init)) } ?? Self.defaultFormats
        selectedScreenshotIDs = request.selectedScreenshotIDs ?? Set(library.screenshots.map(\.id))
        library.$screenshots.assign(to: &$screenshots)
    }

    var isExporting: Bool {
        exportStatus != nil
    }

    var selectedScreenshots: [CapturedScreenshot] {
        screenshots.filter { selectedScreenshotIDs.contains($0.id) }
    }

    var isEveryScreenshotSelected: Bool {
        selectedScreenshots.count == screenshots.count
    }

    var canShare: Bool {
        !isExporting && !(selectedFormats.isEmpty && selectedScreenshots.isEmpty)
    }

    var screenshotSelectionTitle: String {
        let selectedScreenshots = selectedScreenshots
        let countText = "Screenshots (\(selectedScreenshots.count) of \(screenshots.count))"
        guard !selectedScreenshots.isEmpty else { return countText }
        let byteCount = selectedScreenshots.reduce(into: Int64(0)) { $0 += $1.byteCount }
        return "\(countText) · \(ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file))"
    }

    var encryptionNotice: String? {
        guard selectedFormats.contains(.encryptedSession),
              selectedFormats.count > 1 || !selectedScreenshots.isEmpty else { return nil }
        return "The password protects the encrypted session only. Everything else in the ZIP stays readable."
    }

    func isSelected(_ format: SessionArchiveFormat) -> Bool {
        selectedFormats.contains(format)
    }

    func isSelected(_ screenshot: CapturedScreenshot) -> Bool {
        selectedScreenshotIDs.contains(screenshot.id)
    }

    func toggle(_ format: SessionArchiveFormat) {
        selectedFormats.formSymmetricDifference([format])
    }

    func toggle(_ screenshot: CapturedScreenshot) {
        selectedScreenshotIDs.formSymmetricDifference([screenshot.id])
    }

    func toggleEveryScreenshot() {
        selectedScreenshotIDs = isEveryScreenshotSelected ? [] : Set(screenshots.map(\.id))
    }

    func open(_ screenshot: CapturedScreenshot) {
        guard let initialIndex = screenshots.firstIndex(where: { $0.id == screenshot.id }) else { return }
        viewerItem = ScreenshotViewerItem(screenshots: screenshots, initialIndex: initialIndex)
    }

    func reloadEditedScreenshots() {
        Task { await library.refresh() }
    }

    func markAsShared(_ item: SessionArchiveShareItem) {
        library.markAsShared(item.screenshots)
    }

    func share() {
        guard canShare else { return }
        userDefaults.set(selectedFormats.map(\.rawValue), forKey: Self.selectedFormatsDefaultsKey)
        if selectedFormats.contains(.encryptedSession) {
            isPasswordPromptPresented = true
        } else {
            exportArchive(password: nil)
        }
    }

    func share(encryptedWith password: String) {
        exportArchive(password: password)
    }

    func cancelExport() {
        runningExport?.cancel()
        endExport()
    }

    private func exportArchive(password: String?) {
        let content = SessionArchiveContent(documents: makeDocuments(password: password), screenshots: selectedScreenshots)
        let steps = content.steps
        let export = Progress(totalUnitCount: Int64(steps.count))
        runningExport = export
        exportStatus = SessionArchiveExportStatus(steps: steps, completedStepCount: 0)
        progressCancellable = export.publisher(for: \.completedUnitCount)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] completedStepCount in
                self?.exportStatus = SessionArchiveExportStatus(steps: steps, completedStepCount: Int(completedStepCount))
            }
        store.exportSessionArchive(content, reportingTo: export) { [weak self] archiveURL in
            guard let self, runningExport === export else { return }
            endExport()
            presentArchive(at: archiveURL, containing: content.screenshots)
        }
    }

    private func endExport() {
        runningExport = nil
        progressCancellable = nil
        exportStatus = nil
    }

    private func presentArchive(at archiveURL: URL?, containing screenshots: [CapturedScreenshot]) {
        guard let archiveURL else {
            exportErrorMessage = "The ZIP could not be created."
            return
        }
        shareItem = SessionArchiveShareItem(url: archiveURL, screenshots: screenshots)
    }

    private func makeDocuments(password: String?) -> [SessionArchiveDocument] {
        SessionArchiveFormat.allCases.filter(selectedFormats.contains).compactMap { format in
            switch format {
            case .sessionFile: return .sessionFile
            case .htmlReport: return .htmlReport
            case .textReport: return .textReport
            case .encryptedSession: return password.map(SessionArchiveDocument.encryptedSession)
            }
        }
    }
}
