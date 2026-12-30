import Foundation

struct AboutViewModel {
    let sdkVersion = DiagnosticSDKVersion.current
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
