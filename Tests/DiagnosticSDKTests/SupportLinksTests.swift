import XCTest
@testable import DiagnosticSDK

final class SupportLinksTests: XCTestCase {

    func testBugReportIsFilledInWithTheVersionsAndDevice() throws {
        let url = try XCTUnwrap(SupportLinks.bugReport(sdkVersion: "2.1.0", osVersion: "18.2", deviceName: "iPhone 16 Pro"))
        let queryItems = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let body = try XCTUnwrap(queryItems.first { $0.name == "body" }?.value)

        XCTAssertEqual(url.host, "github.com")
        XCTAssertTrue(body.contains("- DiagnosticSDK version: 2.1.0"))
        XCTAssertTrue(body.contains("- iOS version: 18.2"))
        XCTAssertTrue(body.contains("- Device or simulator: iPhone 16 Pro"))
    }

    func testBugReportNeverContainsTheHostApplication() throws {
        let hostBundleIdentifier = "com.example.private-app"
        let metadata = try JSONDecoder().decode(
            TraceMetadata.self,
            from: Data(#"{"appName":"Private App","appVersion":"1.0","bundleIdentifier":"com.example.private-app","osVersion":"18.2","deviceModel":"iPhone17,1"}"#.utf8)
        )

        let address = try XCTUnwrap(AboutViewModel(metadata: metadata).bugReportURL?.absoluteString.removingPercentEncoding)

        XCTAssertFalse(address.contains(hostBundleIdentifier))
        XCTAssertFalse(address.contains("Private App"))
    }
}
