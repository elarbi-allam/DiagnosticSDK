import XCTest
@testable import DiagnosticSDK

final class TraceMetadataTests: XCTestCase {

    func testMissingBuildAndBundleIdentifierAreShownAsUnavailable() {
        let metadata = TraceMetadata(
            appName: nil,
            appVersion: "2.1",
            appBuild: nil,
            bundleIdentifier: nil,
            osVersion: "18.0",
            deviceModel: "iPhone17,1",
            isSimulator: false,
            language: nil,
            timeZone: nil,
            buildConfiguration: nil,
            environmentName: nil,
            sdkVersion: nil
        )

        let snapshotMetadata = DiagnosticSessionSnapshot.Metadata(traceMetadata: metadata)

        XCTAssertEqual(snapshotMetadata.appBuild, "-")
        XCTAssertEqual(snapshotMetadata.bundleIdentifier, "-")
    }

    func testCurrentMetadataReadsTheBuildAndBundleIdentifierWithoutInventingThem() throws {
        let metadata = TraceMetadata.current()
        let encodedMetadata = try JSONSerialization.jsonObject(with: JSONEncoder().encode(metadata)) as? [String: Any]

        XCTAssertEqual(metadata.appBuild, Bundle.main.infoDictionary?["CFBundleVersion"] as? String)
        XCTAssertEqual(metadata.bundleIdentifier, Bundle.main.bundleIdentifier)
        XCTAssertEqual(encodedMetadata?["appBuild"] as? String, metadata.appBuild)
    }

    func testOlderSessionFilesWithoutBuildOrBundleIdentifierStillDecode() throws {
        let olderMetadata = Data(#"{"appVersion":"1.0","osVersion":"17.0","deviceModel":"iPhone15,2"}"#.utf8)

        let metadata = try JSONDecoder().decode(TraceMetadata.self, from: olderMetadata)

        XCTAssertNil(metadata.appBuild)
        XCTAssertNil(metadata.bundleIdentifier)
        XCTAssertNil(metadata.sdkVersion)
        XCTAssertEqual(DiagnosticSessionSnapshot.Metadata(traceMetadata: metadata).sdkVersion, "-")
    }

    func testSessionFilesCarryTheSDKVersion() throws {
        let decodedSession = try SessionTraceJSONCodec.decode(from: SessionTraceJSONCodec.encode(SessionTrace()))

        XCTAssertEqual(decodedSession.metadata.sdkVersion, DiagnosticSDKVersion.current)
    }

    func testEnvironmentNameSetAfterTheSessionStartedIsShown() {
        let formerConfiguration = DiagnosticConfiguration.current
        defer { DiagnosticConfiguration.current = formerConfiguration }
        let store = DiagnosticSessionStore()

        DiagnosticConfiguration.current = DiagnosticConfiguration(environmentName: "Staging")

        XCTAssertEqual(store.makeSnapshot().metadata.environmentName, "Staging")
    }
}
