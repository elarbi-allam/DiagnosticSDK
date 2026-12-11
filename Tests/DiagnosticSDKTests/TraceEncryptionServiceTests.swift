import XCTest
import CryptoKit
@testable import DiagnosticSDK

final class TraceEncryptionServiceTests: XCTestCase {

    private let plainJSON = Data(#"{"sessionId":"A1"}"#.utf8)

    func testEncryptionWritesTheVersionedPasswordKeyDerivation() throws {
        let wrapper = try TraceEncryptionService.encryptTraceJSON(plainJSON, password: "short")

        XCTAssertTrue(wrapper.isEncrypted)
        XCTAssertEqual(wrapper.version, 2)
        XCTAssertEqual(wrapper.keyDerivation, "PBKDF2-SHA256")
        XCTAssertEqual(wrapper.keyDerivationIterations, 600_000)
        XCTAssertEqual(Data(base64Encoded: wrapper.salt)?.count, 16)
    }

    func testAnyNonEmptyPasswordRoundTrips() throws {
        let wrapper = try TraceEncryptionService.encryptTraceJSON(plainJSON, password: "  a  ")

        XCTAssertEqual(try TraceEncryptionService.decryptWrappedTrace(wrapper, password: "a"), plainJSON)
    }

    func testWrongPasswordFails() throws {
        let wrapper = try TraceEncryptionService.encryptTraceJSON(plainJSON, password: "correct")

        XCTAssertThrowsError(try TraceEncryptionService.decryptWrappedTrace(wrapper, password: "wrong"))
    }

    func testComposedAndDecomposedAccentsOpenTheSameFile() throws {
        let wrapper = try TraceEncryptionService.encryptTraceJSON(plainJSON, password: "caf\u{E9}")

        XCTAssertEqual(try TraceEncryptionService.decryptWrappedTrace(wrapper, password: "cafe\u{301}"), plainJSON)
    }

    func testLegacyFilesWithoutVersionStillOpen() throws {
        let salt = Data(repeating: 7, count: 16)
        let legacyKey = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: Data("legacy".utf8)),
            salt: salt,
            info: Data("com.diagnosticsdk.trace-encryption".utf8),
            outputByteCount: 32
        )
        let sealedBox = try AES.GCM.seal(plainJSON, using: legacyKey)
        let legacyWrapper = SecureTraceWrapper(
            isEncrypted: true,
            salt: salt.base64EncodedString(),
            encryptedData: try XCTUnwrap(sealedBox.combined).base64EncodedString()
        )

        XCTAssertEqual(try TraceEncryptionService.decryptWrappedTrace(legacyWrapper, password: "legacy"), plainJSON)
    }

    func testLegacyWrapperEncodingHasNoVersionKeys() throws {
        let legacyWrapper = SecureTraceWrapper(isEncrypted: true, salt: "c2FsdA==", encryptedData: "ZGF0YQ==")

        let encoded = try XCTUnwrap(String(data: JSONEncoder().encode(legacyWrapper), encoding: .utf8))

        XCTAssertFalse(encoded.contains("version"))
    }

    func testNewerFormatVersionIsReported() throws {
        let wrapper = try TraceEncryptionService.encryptTraceJSON(plainJSON, password: "secret")
        let newerWrapper = SecureTraceWrapper(
            isEncrypted: true,
            version: 3,
            keyDerivation: wrapper.keyDerivation,
            keyDerivationIterations: wrapper.keyDerivationIterations,
            salt: wrapper.salt,
            encryptedData: wrapper.encryptedData
        )

        XCTAssertThrowsError(try TraceEncryptionService.decryptWrappedTrace(newerWrapper, password: "secret")) { error in
            guard case TraceEncryptionServiceError.unsupportedFormatVersion = error else {
                return XCTFail("Unexpected error \(error)")
            }
        }
    }

    func testOutOfRangeIterationCountIsRejected() throws {
        let wrapper = try TraceEncryptionService.encryptTraceJSON(plainJSON, password: "secret")
        let tamperedWrapper = SecureTraceWrapper(
            isEncrypted: true,
            version: 2,
            keyDerivation: wrapper.keyDerivation,
            keyDerivationIterations: 1,
            salt: wrapper.salt,
            encryptedData: wrapper.encryptedData
        )

        XCTAssertThrowsError(try TraceEncryptionService.decryptWrappedTrace(tamperedWrapper, password: "secret")) { error in
            guard case TraceEncryptionServiceError.invalidKeyDerivation = error else {
                return XCTFail("Unexpected error \(error)")
            }
        }
    }

    func testEncryptedFileIsRecognisedWhereverItsMarkerIsWritten() throws {
        let largePayload = String(repeating: "A", count: 50_000)
        let markerFirst = #"{"isEncrypted":true,"salt":"c2FsdA==","encryptedData":"\#(largePayload)"}"#
        let markerLast = #"{"salt":"c2FsdA==","encryptedData":"\#(largePayload)","isEncrypted":true}"#

        for json in [markerFirst, markerLast] {
            guard case .encrypted(let wrapper) = try TraceSessionFileLoader.decodeTraceContent(from: try temporaryFile(containing: json)) else {
                return XCTFail("Expected an encrypted trace")
            }
            XCTAssertEqual(wrapper.encryptedData.count, largePayload.count)
        }
    }

    func testPlainTraceIsDecodedAsPlain() throws {
        let plainTraceJSON = String(decoding: try SessionTraceJSONCodec.encode(SessionTrace()), as: UTF8.self)

        guard case .plain = try TraceSessionFileLoader.decodeTraceContent(from: try temporaryFile(containing: plainTraceJSON)) else {
            return XCTFail("Expected a plain trace")
        }
    }

    func testUnencryptedWrapperIsRejected() throws {
        let fileURL = try temporaryFile(containing: #"{"isEncrypted":false,"salt":"c2FsdA==","encryptedData":"AAAA"}"#)

        XCTAssertThrowsError(try TraceSessionFileLoader.decodeTraceContent(from: fileURL)) { error in
            guard case TraceSessionFileLoaderError.unsupportedFormat = error else {
                return XCTFail("Unexpected error \(error)")
            }
        }
    }

    private func temporaryFile(containing json: String) throws -> URL {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).json")
        try Data(json.utf8).write(to: fileURL)
        addTeardownBlock { try? FileManager.default.removeItem(at: fileURL) }
        return fileURL
    }
}
