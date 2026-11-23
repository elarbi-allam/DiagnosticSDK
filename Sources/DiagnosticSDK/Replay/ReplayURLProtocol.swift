import Foundation

#if canImport(DiagnosticSDKObjC)
import DiagnosticSDKObjC
#endif

@objc(DiagnosticReplayURLProtocol)
final class ReplayURLProtocol: URLProtocol {

    private static let deliveryService = ReplayDeliveryService()

    override class func canInit(with request: URLRequest) -> Bool {
        replayedInteraction(for: request, servedCountsByInteractionID: ReplayServeJournal.shared.servedCountsByInteractionID) != nil
    }

    override class func canInit(with task: URLSessionTask) -> Bool {
        guard isReplayRunning, let liveRequest = appRequest(of: task) else { return false }
        guard let matchedInteraction = replayedInteraction(
            for: liveRequest,
            servedCountsByInteractionID: ReplayServeJournal.shared.servedCountsByInteractionID
        ) else {
            return false
        }
        ReplayTaskMatchStore.setMatchedInteraction(matchedInteraction, of: task)
        return true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let liveRequest = task.flatMap(Self.appRequest(of:)) ?? request
        let servedInteraction = ReplayServeJournal.shared.recordServing { servedCounts in
            Self.replayedInteraction(for: liveRequest, servedCountsByInteractionID: servedCounts)
        } ?? matchedInteractionKeptForTask()

        guard
            let servedInteraction,
            let payload = Self.deliveryService.makePayload(request: request, interaction: servedInteraction)
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.resourceUnavailable))
            return
        }

        if let task {
            DiagnosticSDKNetworkHooks.markTaskAsReplayed(task)
        }
        Self.deliveryService.deliver(payload: payload, via: self)
    }

    override func stopLoading() {}

    private func matchedInteractionKeptForTask() -> NetworkInteraction? {
        guard let task, let matchedInteraction = ReplayTaskMatchStore.matchedInteraction(of: task) else { return nil }
        ReplayServeJournal.shared.recordServing(ofInteractionID: matchedInteraction.id)
        return matchedInteraction
    }

    private static var isReplayRunning: Bool {
        DiagnosticRuntimeState.isRunning.value && ReplayStateMirror.current.value.isReplayActive
    }

    private static func replayedInteraction(
        for request: URLRequest,
        servedCountsByInteractionID: [String: Int]
    ) -> NetworkInteraction? {
        guard DiagnosticRuntimeState.isRunning.value, request.url?.usesHTTPScheme == true else { return nil }

        let replayState = ReplayStateMirror.current.value
        guard replayState.isReplayActive, let liveDescription = ReplayRequestDescription(liveRequest: request) else {
            return nil
        }

        return ReplayMatchEngine.shared.findMatch(
            for: liveDescription,
            in: replayState,
            servedCountsByInteractionID: servedCountsByInteractionID
        )
    }

    private static func appRequest(of task: URLSessionTask) -> URLRequest? {
        guard let request = task.originalRequest ?? task.currentRequest else { return nil }
        return requestIncludingUploadBody(request, of: task)
    }

    private static func requestIncludingUploadBody(_ request: URLRequest, of task: URLSessionTask) -> URLRequest {
        guard request.httpBody == nil else { return request }
        let taskBody = task.originalRequest?.httpBody
            ?? task.currentRequest?.httpBody
            ?? DiagnosticSDKNetworkHooks.uploadBody(for: task)
        guard let taskBody else { return request }
        var requestWithUploadBody = request
        requestWithUploadBody.httpBody = taskBody
        return requestWithUploadBody
    }
}

private enum ReplayTaskMatchStore {
    private final class MatchedInteractionBox {
        let interaction: NetworkInteraction

        init(interaction: NetworkInteraction) {
            self.interaction = interaction
        }
    }

    private static var matchedInteractionKey: UInt8 = 0

    static func setMatchedInteraction(_ interaction: NetworkInteraction, of task: URLSessionTask) {
        objc_setAssociatedObject(task, &matchedInteractionKey, MatchedInteractionBox(interaction: interaction), .OBJC_ASSOCIATION_RETAIN)
    }

    static func matchedInteraction(of task: URLSessionTask) -> NetworkInteraction? {
        (objc_getAssociatedObject(task, &matchedInteractionKey) as? MatchedInteractionBox)?.interaction
    }
}
