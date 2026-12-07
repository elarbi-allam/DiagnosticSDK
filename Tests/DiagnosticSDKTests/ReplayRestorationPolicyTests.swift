import XCTest
@testable import DiagnosticSDK

final class ReplayRestorationPolicyTests: XCTestCase {

    private var suiteName: String!
    private var userDefaults: UserDefaults!
    private var persistenceStore: ReplayPersistenceStore!
    private let now = Date(timeIntervalSince1970: 1_000_000)

    override func setUpWithError() throws {
        try super.setUpWithError()
        suiteName = "ReplayRestorationPolicyTests.\(UUID().uuidString)"
        userDefaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        persistenceStore = ReplayPersistenceStore(userDefaults: userDefaults)
    }

    override func tearDown() {
        userDefaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testReplayUsedWithinADayIsRestored() {
        persistenceStore.activeTraceFileName = "Dx_checkout.json"
        persistenceStore.lastReplayUseDate = now.addingTimeInterval(-ReplayRestorationPolicy.restorationLifetime + 60)

        XCTAssertEqual(
            makePolicy().pendingRestoration(),
            PendingReplayRestoration(traceName: "Dx_checkout.json", isRequestedByLaunchArgument: false)
        )
    }

    func testReplayUnusedForMoreThanADayIsForgotten() {
        persistenceStore.activeTraceFileName = "Dx_checkout.json"
        persistenceStore.lastReplayUseDate = now.addingTimeInterval(-ReplayRestorationPolicy.restorationLifetime - 60)

        XCTAssertNil(makePolicy().pendingRestoration())
        XCTAssertNil(persistenceStore.activeTraceFileName)
    }

    func testReplayWithoutKnownUseDateIsForgotten() {
        persistenceStore.activeTraceFileName = "Dx_checkout.json"

        XCTAssertNil(makePolicy().pendingRestoration())
        XCTAssertNil(persistenceStore.activeTraceFileName)
    }

    func testLaunchArgumentWinsOverThePersistedReplay() throws {
        persistenceStore.activeTraceFileName = "Dx_checkout.json"
        persistenceStore.lastReplayUseDate = now
        let launchArgumentsSuiteName = "\(suiteName!).arguments"
        let launchArguments = try XCTUnwrap(UserDefaults(suiteName: launchArgumentsSuiteName))
        defer { launchArguments.removePersistentDomain(forName: launchArgumentsSuiteName) }
        launchArguments.set("Dx_login", forKey: ReplayRestorationPolicy.launchArgumentKey)

        XCTAssertEqual(
            makePolicy(launchArguments: launchArguments).pendingRestoration(),
            PendingReplayRestoration(traceName: "Dx_login", isRequestedByLaunchArgument: true)
        )
    }

    func testNothingIsRestoredWithoutPersistedReplay() {
        XCTAssertNil(makePolicy().pendingRestoration())
    }

    private func makePolicy(launchArguments: UserDefaults? = nil) -> ReplayRestorationPolicy {
        let now = now
        return ReplayRestorationPolicy(
            persistenceStore: persistenceStore,
            launchArguments: launchArguments ?? userDefaults,
            now: { now }
        )
    }
}
