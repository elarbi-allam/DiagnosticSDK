import XCTest
@testable import DiagnosticSDK

final class DiagnosticUXBehaviorTests: XCTestCase {

    func testSelfSizingTextHeightMatchesAFreshMeasureAfterTextWidthOrLineLimitChanges() {
        let coordinator = DiagnosticTextViewCoordinator()
        let textView = coordinator.makeTextView(textViewClass: SelfSizingTextView.self)
        textView.isScrollEnabled = false
        textView.textContainerInset = .zero
        let freshHeight = { (width: CGFloat) in ceil(textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height) }

        coordinator.display(NSAttributedString(string: "short"))
        let shortTextHeight = coordinator.fittingHeight(of: textView, width: 200)
        XCTAssertEqual(shortTextHeight, freshHeight(200))

        coordinator.display(NSAttributedString(string: String(repeating: "wrapping words ", count: 40)))
        let longTextHeight = coordinator.fittingHeight(of: textView, width: 200)
        XCTAssertEqual(longTextHeight, freshHeight(200))
        XCTAssertGreaterThan(longTextHeight, shortTextHeight)
        XCTAssertEqual(coordinator.fittingHeight(of: textView, width: 200), longTextHeight)

        let narrowHeight = coordinator.fittingHeight(of: textView, width: 120)
        XCTAssertEqual(narrowHeight, freshHeight(120))
        XCTAssertGreaterThan(narrowHeight, longTextHeight)

        textView.textContainer.maximumNumberOfLines = 2
        XCTAssertEqual(coordinator.fittingHeight(of: textView, width: 120), freshHeight(120))
        XCTAssertLessThan(coordinator.fittingHeight(of: textView, width: 120), narrowHeight)
    }

    func testSafeExportNeedsTwoMatchingNonEmptyPasswords() {
        XCTAssertFalse(DiagnosticSafeExportPassword.isAcceptable(password: "", confirmation: ""))
        XCTAssertFalse(DiagnosticSafeExportPassword.isAcceptable(password: "   ", confirmation: "   "))
        XCTAssertFalse(DiagnosticSafeExportPassword.isAcceptable(password: "secret", confirmation: "secrte"))
        XCTAssertTrue(DiagnosticSafeExportPassword.isAcceptable(password: "secret", confirmation: "secret"))
    }

    func testSafeExportConfirmationStateFollowsTheTypedPasswords() {
        XCTAssertEqual(DiagnosticSafeExportPassword.confirmationState(password: "secret", confirmation: ""), .awaitingConfirmation)
        XCTAssertEqual(DiagnosticSafeExportPassword.confirmationState(password: "secret", confirmation: "secr"), .mismatch)
        XCTAssertEqual(DiagnosticSafeExportPassword.confirmationState(password: "secret", confirmation: "secret"), .match)
    }

    func testSafeExportPromptMessageGuidesThePasswordEntry() {
        XCTAssertTrue(DiagnosticSafeExportPassword.promptMessage(password: "", confirmation: "", generatedPassphrase: nil).contains("AES-256"))
        XCTAssertEqual(
            DiagnosticSafeExportPassword.promptMessage(password: "secret", confirmation: "secr", generatedPassphrase: nil),
            "The passwords don't match."
        )
        XCTAssertTrue(DiagnosticSafeExportPassword.promptMessage(password: "secret", confirmation: "secret", generatedPassphrase: nil).hasPrefix("Passwords match."))
        XCTAssertTrue(
            DiagnosticSafeExportPassword.promptMessage(password: "oak-tide-fox-42", confirmation: "oak-tide-fox-42", generatedPassphrase: "oak-tide-fox-42")
                .hasPrefix("Passphrase generated.")
        )
    }

    func testGeneratedPassphraseHasThreeShortWordsAndANumber() {
        let passphrase = DiagnosticSafeExportPassword.generatePassphrase()
        let parts = passphrase.split(separator: "-")

        XCTAssertEqual(parts.count, 4)
        XCTAssertNotNil(Int(parts[3]))
        XCTAssertLessThanOrEqual(passphrase.count, 23)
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

    func testPagedDetailNeighboursFollowTheDisplayedOrder() {
        let interactionIDs = ["newest", "middle", "oldest"]

        XCTAssertTrue(interactionIDs.neighbours(of: "newest") == (nil, "middle"))
        XCTAssertTrue(interactionIDs.neighbours(of: "middle") == ("newest", "oldest"))
        XCTAssertTrue(interactionIDs.neighbours(of: "oldest") == ("middle", nil))
        XCTAssertTrue(interactionIDs.neighbours(of: "removed") == (nil, nil))
        XCTAssertTrue([String]().neighbours(of: "newest") == (nil, nil))
    }

    @MainActor
    func testResponseEditorReportsUnsavedChangesOnlyWhileTheEditDiffersFromTheOpenedResponse() {
        let viewModel = ReplayResponseEditorViewModel(target: ReplayResponseEditorTarget(interactionID: UUID().uuidString))
        XCTAssertFalse(viewModel.hasUnsavedChanges)

        viewModel.statusCode = 500
        XCTAssertTrue(viewModel.hasUnsavedChanges)

        viewModel.statusCode = 200
        XCTAssertFalse(viewModel.hasUnsavedChanges)

        viewModel.removeBody()
        XCTAssertTrue(viewModel.hasUnsavedChanges)
    }

    @MainActor
    func testResponseEditorCountsANetworkFailureAsUnsavedOnlyOnceOneIsChosen() {
        let viewModel = ReplayResponseEditorViewModel(target: ReplayResponseEditorTarget(interactionID: UUID().uuidString))

        viewModel.mode = .networkFailure
        XCTAssertFalse(viewModel.hasUnsavedChanges)

        viewModel.simulatedNetworkFailure = .networkConnectionLost
        XCTAssertTrue(viewModel.hasUnsavedChanges)

        viewModel.mode = .response
        XCTAssertFalse(viewModel.hasUnsavedChanges)
    }
}
