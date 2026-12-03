import XCTest
@testable import DiagnosticSDK

final class ReplayTraceRestorationResolverTests: XCTestCase {

    private static let traceFileName = "Dx_ABC.json"

    func testExistingReadableTraceIsRestorable() {
        let resolver = ReplayTraceRestorationResolver(
            fileService: StubTraceFileService(listing: .success([Self.traceFile(named: Self.traceFileName)])),
            loadTrace: { _ in SessionTrace() }
        )

        guard case .restorable(_, let traceFileID) = resolver.restoration(ofTraceFileNamed: Self.traceFileName) else {
            return XCTFail("Expected a restorable trace")
        }
        XCTAssertEqual(traceFileID, Self.traceFile(named: Self.traceFileName).id)
    }

    func testDeletedTraceIsReportedAsDeleted() {
        let resolver = ReplayTraceRestorationResolver(
            fileService: StubTraceFileService(listing: .success([Self.traceFile(named: "Dx_OTHER.json")])),
            loadTrace: { _ in SessionTrace() }
        )

        guard case .traceFileDeleted = resolver.restoration(ofTraceFileNamed: Self.traceFileName) else {
            return XCTFail("Expected the trace to be reported as deleted")
        }
    }

    func testUnlistableDocumentsKeepTheReplayForLater() {
        let resolver = ReplayTraceRestorationResolver(
            fileService: StubTraceFileService(listing: .failure(CocoaError(.fileReadNoPermission))),
            loadTrace: { _ in SessionTrace() }
        )

        guard case .temporarilyUnreadable = resolver.restoration(ofTraceFileNamed: Self.traceFileName) else {
            return XCTFail("Expected a temporary failure")
        }
    }

    func testUnreadableTraceKeepsTheReplayForLater() {
        let resolver = ReplayTraceRestorationResolver(
            fileService: StubTraceFileService(listing: .success([Self.traceFile(named: Self.traceFileName)])),
            loadTrace: { _ in throw TraceSessionFileLoaderError.fileReadFailed }
        )

        guard case .temporarilyUnreadable = resolver.restoration(ofTraceFileNamed: Self.traceFileName) else {
            return XCTFail("Expected a temporary failure")
        }
    }

    func testEncryptedTraceIsReportedAsPasswordRequired() {
        let resolver = ReplayTraceRestorationResolver(
            fileService: StubTraceFileService(listing: .success([Self.traceFile(named: Self.traceFileName)])),
            loadTrace: { _ in throw TraceSessionFileLoaderError.passwordRequired }
        )

        guard case .passwordRequired = resolver.restoration(ofTraceFileNamed: Self.traceFileName) else {
            return XCTFail("Expected the trace to require a password")
        }
    }

    private static func traceFile(named fileName: String) -> DiagnosticTraceFileInfo {
        let url = URL(fileURLWithPath: "/tmp").appendingPathComponent(fileName)
        return DiagnosticTraceFileInfo(
            id: url.path,
            url: url,
            fileName: fileName,
            recordingDate: Date(timeIntervalSince1970: 0),
            byteCount: 0,
            source: .session,
            summary: nil
        )
    }
}

private struct StubTraceFileService: SessionHistoryFileServicing {
    let listing: Result<[DiagnosticTraceFileInfo], Error>

    func listTraceFiles() throws -> [DiagnosticTraceFileInfo] {
        try listing.get()
    }

    func deleteFile(at fileURL: URL) throws -> SessionHistoryFileService.DeletionReport {
        throw CocoaError(.featureUnsupported)
    }

    func copyImportedJSONToDocuments(from sourceURL: URL) throws -> URL {
        throw CocoaError(.featureUnsupported)
    }

    func createSafeExportTemporaryFile(from traceFileURL: URL, password: String) throws -> URL {
        throw CocoaError(.featureUnsupported)
    }

    func createReadableReportTemporaryFile(from traceFileURL: URL, format: SessionReportFormat) throws -> URL {
        throw CocoaError(.featureUnsupported)
    }

    func createShareableTraceFile(from traceFileURL: URL) throws -> URL {
        throw CocoaError(.featureUnsupported)
    }
}
