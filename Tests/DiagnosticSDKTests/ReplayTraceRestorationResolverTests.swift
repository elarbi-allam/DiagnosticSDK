import XCTest
@testable import DiagnosticSDK

final class ReplayTraceRestorationResolverTests: XCTestCase {

    private static let traceFileName = "Dx_ABC.json"

    func testExistingReadableTraceIsLoadableOnStartWithoutBeingDecoded() {
        let resolver = ReplayTraceRestorationResolver(
            fileService: StubTraceFileService(listing: .success([Self.traceFile(named: Self.traceFileName)])),
            inspectTraceContent: { _ in .plain(Self.plainTraceOutline) },
            decodePlainTrace: { _ in
                XCTFail("The trace must not be decoded before the replay starts")
                return SessionTrace()
            }
        )

        guard case .loadableOnStart(let traceFile) = resolver.restoration(ofTraceNamed: Self.traceFileName) else {
            return XCTFail("Expected a trace loadable on start")
        }
        XCTAssertEqual(traceFile.traceFileID, Self.traceFile(named: Self.traceFileName).id)
        XCTAssertEqual(traceFile.url, Self.traceFile(named: Self.traceFileName).url)
    }

    func testLoadableTraceIsDecodedWhenTheReplayStarts() {
        let traceFile = ReplayTraceFile(url: Self.traceFile(named: Self.traceFileName).url, traceFileID: "trace-id")
        let resolver = ReplayTraceRestorationResolver(
            fileService: StubTraceFileService(listing: .failure(CocoaError(.fileReadNoPermission))),
            decodePlainTrace: { url in
                XCTAssertEqual(url, traceFile.url)
                return SessionTrace()
            }
        )

        guard case .restorable(_, let traceFileID) = resolver.restoration(of: traceFile) else {
            return XCTFail("Expected a restorable trace")
        }
        XCTAssertEqual(traceFileID, "trace-id")
    }

    func testLoadableTraceThatCannotBeDecodedOnStartIsUnreadable() {
        let resolver = ReplayTraceRestorationResolver(
            fileService: StubTraceFileService(listing: .success([])),
            decodePlainTrace: { _ in throw TraceSessionFileLoaderError.unsupportedFormat }
        )

        guard case .unreadable = resolver.restoration(of: ReplayTraceFile(url: Self.traceFile(named: Self.traceFileName).url, traceFileID: "trace-id")) else {
            return XCTFail("Expected the trace to be reported as unreadable")
        }
    }

    func testLoadableTraceThatCannotBeReadOnStartIsTemporarilyUnreadable() {
        let resolver = ReplayTraceRestorationResolver(
            fileService: StubTraceFileService(listing: .success([])),
            decodePlainTrace: { _ in throw TraceSessionFileLoaderError.fileReadFailed }
        )

        guard case .temporarilyUnreadable = resolver.restoration(of: ReplayTraceFile(url: Self.traceFile(named: Self.traceFileName).url, traceFileID: "trace-id")) else {
            return XCTFail("Expected a temporary failure")
        }
    }

    func testDeletedTraceIsReportedAsDeleted() {
        let resolver = ReplayTraceRestorationResolver(
            fileService: StubTraceFileService(listing: .success([Self.traceFile(named: "Dx_OTHER.json")])),
            inspectTraceContent: { _ in .plain(Self.plainTraceOutline) }
        )

        guard case .traceFileDeleted = resolver.restoration(ofTraceNamed: Self.traceFileName) else {
            return XCTFail("Expected the trace to be reported as deleted")
        }
    }

    func testUnlistableDocumentsKeepTheReplayForLater() {
        let resolver = ReplayTraceRestorationResolver(
            fileService: StubTraceFileService(listing: .failure(CocoaError(.fileReadNoPermission))),
            inspectTraceContent: { _ in .plain(Self.plainTraceOutline) }
        )

        guard case .temporarilyUnreadable = resolver.restoration(ofTraceNamed: Self.traceFileName) else {
            return XCTFail("Expected a temporary failure")
        }
    }

    func testCorruptedTraceIsReportedAsUnreadable() {
        let resolver = ReplayTraceRestorationResolver(
            fileService: StubTraceFileService(listing: .success([Self.traceFile(named: Self.traceFileName)])),
            inspectTraceContent: { _ in throw TraceSessionFileLoaderError.unsupportedFormat }
        )

        guard case .unreadable = resolver.restoration(ofTraceNamed: Self.traceFileName) else {
            return XCTFail("Expected the trace to be reported as unreadable")
        }
    }

    func testWrongPasswordIsReportedAsRejected() {
        let resolver = ReplayTraceRestorationResolver(
            fileService: StubTraceFileService(listing: .success([])),
            decryptTrace: { _, _ in throw TraceSessionFileLoaderError.wrongPasswordOrCorruptedFile }
        )

        guard case .passwordRejected = resolver.restoration(of: Self.encryptedTrace, password: "wrong") else {
            return XCTFail("Expected the password to be rejected")
        }
    }

    func testBlankPasswordKeepsAskingForThePassword() {
        let resolver = ReplayTraceRestorationResolver(
            fileService: StubTraceFileService(listing: .success([])),
            decryptTrace: { _, _ in SessionTrace() }
        )

        guard case .passwordRequired = resolver.restoration(of: Self.encryptedTrace, password: "  ") else {
            return XCTFail("Expected the trace to still require a password")
        }
    }

    func testUnlockDecryptsTheKeptWrapperWithoutReadingTheFileAgain() {
        let resolver = ReplayTraceRestorationResolver(
            fileService: StubTraceFileService(listing: .failure(CocoaError(.fileReadNoPermission))),
            inspectTraceContent: { _ in throw TraceSessionFileLoaderError.fileReadFailed },
            decryptTrace: { wrapper, password in
                XCTAssertEqual(wrapper, Self.encryptedTrace.wrapper)
                XCTAssertEqual(password, "secret")
                return SessionTrace()
            }
        )

        guard case .restorable(_, let traceFileID) = resolver.restoration(of: Self.encryptedTrace, password: " secret ") else {
            return XCTFail("Expected the unlocked trace to be restorable")
        }
        XCTAssertEqual(traceFileID, Self.encryptedTrace.traceFileID)
    }

    func testTraceCanBeNamedWithoutItsExtension() {
        let resolver = ReplayTraceRestorationResolver(
            fileService: StubTraceFileService(listing: .success([Self.traceFile(named: Self.traceFileName)])),
            inspectTraceContent: { _ in .plain(Self.plainTraceOutline) }
        )

        guard case .loadableOnStart = resolver.restoration(ofTraceNamed: "Dx_ABC") else {
            return XCTFail("Expected a trace loadable on start")
        }
    }

    func testFileReadFailureKeepsTheReplayForLater() {
        let resolver = ReplayTraceRestorationResolver(
            fileService: StubTraceFileService(listing: .success([Self.traceFile(named: Self.traceFileName)])),
            inspectTraceContent: { _ in throw TraceSessionFileLoaderError.fileReadFailed }
        )

        guard case .temporarilyUnreadable = resolver.restoration(ofTraceNamed: Self.traceFileName) else {
            return XCTFail("Expected a temporary failure")
        }
    }

    func testEncryptedTraceIsReportedAsPasswordRequired() {
        let resolver = ReplayTraceRestorationResolver(
            fileService: StubTraceFileService(listing: .success([Self.traceFile(named: Self.traceFileName)])),
            inspectTraceContent: { _ in .encrypted(Self.encryptedTrace.wrapper) }
        )

        guard case .passwordRequired(let encryptedTrace) = resolver.restoration(ofTraceNamed: Self.traceFileName) else {
            return XCTFail("Expected the trace to require a password")
        }
        XCTAssertEqual(encryptedTrace.traceFileID, Self.traceFile(named: Self.traceFileName).id)
    }

    private static let plainTraceOutline = try! SessionTraceOutline.decode(from: SessionTraceJSONCodec.encode(SessionTrace()))

    private static let encryptedTrace = EncryptedReplayTrace(
        wrapper: SecureTraceWrapper(isEncrypted: true, salt: "salt", encryptedData: "data"),
        traceFileID: "/tmp/Dx_ABC.json"
    )

    private static func traceFile(named fileName: String) -> DiagnosticTraceFileInfo {
        let url = URL(fileURLWithPath: "/tmp").appendingPathComponent(fileName)
        return DiagnosticTraceFileInfo(
            id: url.path,
            url: url,
            fileName: fileName,
            recordingDate: Date(timeIntervalSince1970: 0),
            byteCount: 0,
            source: .session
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

    func inspectImportedTrace(at sourceURL: URL) throws -> TraceImportCandidate {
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
