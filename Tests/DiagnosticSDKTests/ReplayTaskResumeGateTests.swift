import XCTest
@testable import DiagnosticSDK

final class ReplayTaskResumeGateTests: XCTestCase {

    private let session = URLSession(configuration: .ephemeral)

    override func tearDown() {
        session.invalidateAndCancel()
        super.tearDown()
    }

    func testResumesAreHeldThenPerformedInOrderOnRelease() {
        let gate = ReplayTaskResumeGate()
        var performedResumes: [String] = []
        gate.startHolding()

        XCTAssertTrue(gate.holdResume(of: makeTask("https://api.example.com/config"), performingResumeWhenReleased: { performedResumes.append("config") }))
        XCTAssertTrue(gate.holdResume(of: makeTask("https://api.example.com/flags"), performingResumeWhenReleased: { performedResumes.append("flags") }))
        XCTAssertTrue(performedResumes.isEmpty)

        gate.releaseHeldTasks()

        XCTAssertEqual(performedResumes, ["config", "flags"])
    }

    func testResumesAreNeverHeldOnceReleased() {
        let gate = ReplayTaskResumeGate()
        gate.startHolding()
        gate.releaseHeldTasks()

        XCTAssertFalse(gate.holdResume(of: makeTask("https://api.example.com/config"), performingResumeWhenReleased: {}))
    }

    func testNonHTTPTasksAreNeverHeld() {
        let gate = ReplayTaskResumeGate()
        gate.startHolding()

        XCTAssertFalse(gate.holdResume(of: makeTask("file:///tmp/data.json"), performingResumeWhenReleased: {}))
    }

    private func makeTask(_ url: String) -> URLSessionTask {
        session.dataTask(with: URL(string: url)!)
    }
}
