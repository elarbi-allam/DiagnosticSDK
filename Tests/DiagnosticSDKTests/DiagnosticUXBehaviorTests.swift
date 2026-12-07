import XCTest
@testable import DiagnosticSDK

final class DiagnosticUXBehaviorTests: XCTestCase {

    func testSafeExportNeedsTwoMatchingNonEmptyPasswords() {
        XCTAssertFalse(DiagnosticSafeExportPassword.isAcceptable(password: "", confirmation: ""))
        XCTAssertFalse(DiagnosticSafeExportPassword.isAcceptable(password: "   ", confirmation: "   "))
        XCTAssertFalse(DiagnosticSafeExportPassword.isAcceptable(password: "secret", confirmation: "secrte"))
        XCTAssertTrue(DiagnosticSafeExportPassword.isAcceptable(password: "secret", confirmation: "secret"))
    }

    func testGeneratedPassphraseHasFourWordsAndANumber() {
        let parts = DiagnosticSafeExportPassword.generatePassphrase().split(separator: "-")

        XCTAssertEqual(parts.count, 5)
        XCTAssertNotNil(Int(parts[4]))
    }

    func testFailedFilterMatchesTransportFailuresOnly() {
        XCTAssertTrue(TraceHTTPStatusFilter.failed.matches(0))
        XCTAssertFalse(TraceHTTPStatusFilter.failed.matches(500))
        XCTAssertFalse(TraceHTTPStatusFilter.failed.matches(nil))
    }

    func testRequestCountShowsVisibleOverTotalOnlyWhenFiltered() {
        let screen = DiagnosticSessionSnapshot.Screen(id: "home", name: "Home", enteredAt: Date(), exitedAt: nil, interactions: [])

        XCTAssertEqual(TraceSessionListFiltering.requestCountTitle(visibleScreens: [screen], totalCount: 310, isFiltered: false), "Total Requests: 310")
        XCTAssertEqual(TraceSessionListFiltering.requestCountTitle(visibleScreens: [screen], totalCount: 310, isFiltered: true), "Requests: 0 / 310")
    }
}
