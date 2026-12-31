import Foundation

struct WebsiteTool: Identifiable {
    let symbolName: String
    let title: String
    let explanation: String

    var id: String { title }
}

struct AboutViewModel {
    let sdkVersion = DiagnosticSDKVersion.current
    let changelogURL = SupportLinks.changelog
    let websiteAddress = SupportLinks.websiteAddress
    let websiteTools = [
        WebsiteTool(
            symbolName: "play.rectangle",
            title: "Guided Tour",
            explanation: "The video guide: every feature shown step by step on an iPhone, with a voice that explains it."
        ),
        WebsiteTool(
            symbolName: "square.and.pencil",
            title: "Session Studio",
            explanation: "Edit a recorded session or write mock responses, then replay them on this device."
        ),
        WebsiteTool(
            symbolName: "switch.2",
            title: "Playground",
            explanation: "Set up the SDK visually and copy the Swift code into your app."
        ),
        WebsiteTool(
            symbolName: "book",
            title: "Documentation",
            explanation: "Guides and every option explained."
        )
    ]
    let bugReportURL: URL?

    init(metadata: TraceMetadata = .current()) {
        let snapshotMetadata = DiagnosticSessionSnapshot.Metadata(traceMetadata: metadata)
        bugReportURL = SupportLinks.bugReport(
            sdkVersion: sdkVersion,
            osVersion: snapshotMetadata.osVersion,
            deviceName: snapshotMetadata.deviceName
        )
    }
}
