import Combine
import Foundation

#if canImport(DiagnosticSDKObjC)
import DiagnosticSDKObjC
#endif

final class ReplayTaskResumeGate: NSObject, DiagnosticSDKTaskResumeGating {

    private let lock = NSLock()
    private var isHoldingResumes = false
    private var heldResumes: [() -> Void] = []
    private let heldTaskCountSubject = CurrentValueSubject<Int, Never>(0)

    var heldTaskCountPublisher: AnyPublisher<Int, Never> {
        heldTaskCountSubject
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    func startHolding() {
        lock.lock()
        defer { lock.unlock() }
        isHoldingResumes = true
    }

    func releaseHeldTasks() {
        lock.lock()
        isHoldingResumes = false
        let resumesToPerform = heldResumes
        heldResumes = []
        heldTaskCountSubject.send(0)
        lock.unlock()
        resumesToPerform.forEach { $0() }
    }

    func holdResume(of task: URLSessionTask, performingResumeWhenReleased performResume: @escaping () -> Void) -> Bool {
        guard Self.isApplicationRequest(task) else { return false }
        lock.lock()
        defer { lock.unlock() }
        guard isHoldingResumes else { return false }
        heldResumes.append(performResume)
        heldTaskCountSubject.send(heldResumes.count)
        return true
    }

    private static func isApplicationRequest(_ task: URLSessionTask) -> Bool {
        guard (task.originalRequest ?? task.currentRequest)?.url?.usesHTTPScheme == true else { return false }
        return !DiagnosticSDKNetworkHooks.isTaskExcludedFromCapture(task) && DiagnosticSDKNetworkHooks.relayOriginTask(for: task) == nil
    }
}
