import Foundation

#if canImport(DiagnosticSDKObjC)
import DiagnosticSDKObjC
#endif

@objc(DiagnosticReplayURLProtocol)
final class ReplayURLProtocol: URLProtocol {

    private static let deliveryService = ReplayDeliveryService()

    override class func canInit(with request: URLRequest) -> Bool {
        replayedInteraction(for: request) != nil
    }

    override class func canInit(with task: URLSessionTask) -> Bool {
        guard let request = task.currentRequest else { return false }
        return canInit(with: requestIncludingUploadBody(request, of: task))
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let liveRequest = task.map { Self.requestIncludingUploadBody(request, of: $0) } ?? request
        guard
            let replayedInteraction = Self.replayedInteraction(for: liveRequest),
            let payload = Self.deliveryService.makePayload(request: request, interaction: replayedInteraction)
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.resourceUnavailable))
            return
        }

        ReplayServeJournal.shared.recordServing(ofInteractionID: replayedInteraction.id)
        if let task {
            DiagnosticSDKNetworkHooks.markTaskAsReplayed(task)
        }
        Self.deliveryService.deliver(payload: payload, via: self)
    }

    override func stopLoading() {}

    private static func replayedInteraction(for request: URLRequest) -> NetworkInteraction? {
        guard DiagnosticRuntimeState.isRunning.value, request.url?.usesHTTPScheme == true else { return nil }

        let replayState = ReplayStateMirror.current.value
        guard
            replayState.isReplayActive,
            let liveDescription = ReplayRequestDescription(liveRequest: request)
        else {
            return nil
        }

        return ReplayMatchEngine.shared.findMatch(
            for: liveDescription,
            in: replayState,
            servedCountsByInteractionID: ReplayServeJournal.shared.servedCountsByInteractionID
        )
    }

    private static func requestIncludingUploadBody(_ request: URLRequest, of task: URLSessionTask) -> URLRequest {
        guard request.httpBody == nil, let uploadBody = DiagnosticSDKNetworkHooks.uploadBody(for: task) else {
            return request
        }
        var requestWithUploadBody = request
        requestWithUploadBody.httpBody = uploadBody
        return requestWithUploadBody
    }
}
