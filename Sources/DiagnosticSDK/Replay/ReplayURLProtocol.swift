import Foundation

#if canImport(DiagnosticSDKObjC)
import DiagnosticSDKObjC
#endif

@objc(DiagnosticReplayURLProtocol)
final class ReplayURLProtocol: URLProtocol {

    private static let matchEngine = ReplayMatchEngine()
    private static let deliveryService = ReplayDeliveryService()

    override class func canInit(with task: URLSessionTask) -> Bool {
        guard let liveRequest = task.requestIncludingUploadBody else { return false }

        let canReplayTask = canReplay(liveRequest)
        if !canReplayTask {
            reportMismatchOnce(of: task, liveRequest: liveRequest)
        }
        return canReplayTask
    }

    override class func canInit(with request: URLRequest) -> Bool {
        canReplay(request)
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let liveRequest = task?.requestIncludingUploadBody ?? request

        guard
            let replayState = Self.activeReplayState(for: liveRequest),
            let replayedInteraction = Self.matchEngine.consumeMatch(for: liveRequest, in: replayState),
            let payload = Self.deliveryService.makePayload(request: request, interaction: replayedInteraction)
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.resourceUnavailable))
            return
        }

        if let task {
            DiagnosticSDKNetworkHooks.markTaskAsReplayed(task)
        }
        ReplayActivityJournal.shared.recordServedInteraction(
            withID: replayedInteraction.id,
            traceActivationID: replayState.traceActivationID
        )
        Self.deliveryService.deliver(payload: payload, via: self)
    }

    override func stopLoading() {}

    private static func canReplay(_ liveRequest: URLRequest) -> Bool {
        guard let replayState = activeReplayState(for: liveRequest) else { return false }
        return matchEngine.containsMatch(for: liveRequest, in: replayState)
    }

    private static func reportMismatchOnce(of task: URLSessionTask, liveRequest: URLRequest) {
        guard
            !DiagnosticSDKNetworkHooks.isReplayMismatchReported(for: task),
            let replayState = activeReplayState(for: liveRequest),
            let mismatch = matchEngine.closestMismatch(for: liveRequest, in: replayState)
        else {
            return
        }

        DiagnosticSDKNetworkHooks.markReplayMismatchAsReported(for: task)
        ReplayActivityJournal.shared.recordMismatch(mismatch, traceActivationID: replayState.traceActivationID)
    }

    private static func activeReplayState(for liveRequest: URLRequest) -> ReplayNetworkingState? {
        guard DiagnosticRuntimeState.isRunning.value, liveRequest.url?.usesHTTPScheme == true else { return nil }

        let replayState = ReplayStateMirror.current.value
        guard replayState.isReplayActive, replayState.activeTrace != nil else { return nil }
        return replayState
    }
}
