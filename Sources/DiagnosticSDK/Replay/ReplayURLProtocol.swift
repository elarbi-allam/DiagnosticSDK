import Foundation

#if canImport(DiagnosticSDKObjC)
import DiagnosticSDKObjC
#endif

@objc(DiagnosticReplayURLProtocol)
final class ReplayURLProtocol: URLProtocol {

    private static let deliveryService = ReplayDeliveryService()

    override class func canInit(with request: URLRequest) -> Bool {
        guard isReplayRunning, let liveDescription = liveDescription(of: request) else { return false }
        return replayedInteraction(
            for: liveDescription,
            servedCountsByInteractionID: ReplayServeJournal.shared.servedCountsByInteractionID
        ) != nil
    }

    override class func canInit(with task: URLSessionTask) -> Bool {
        guard isReplayRunning, let liveRequest = appRequest(of: task), let liveDescription = liveDescription(of: liveRequest) else {
            return false
        }
        guard let matchedInteraction = replayedInteraction(
            for: liveDescription,
            servedCountsByInteractionID: ReplayServeJournal.shared.servedCountsByInteractionID
        ) else {
            return false
        }
        ReplayTaskMatchStore.setMatch(ReplayTaskMatch(liveDescription: liveDescription, interaction: matchedInteraction), of: task)
        return true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let taskMatch = task.flatMap(ReplayTaskMatchStore.match(of:))
        let liveDescription = taskMatch?.liveDescription ?? Self.liveDescription(of: task.flatMap(Self.appRequest(of:)) ?? request)
        let servedInteraction = liveDescription.flatMap { liveDescription in
            ReplayServeJournal.shared.recordServing { servedCounts in
                Self.replayedInteraction(for: liveDescription, servedCountsByInteractionID: servedCounts)
            }
        } ?? keptInteraction(of: taskMatch)

        guard
            let servedInteraction,
            let payload = Self.deliveryService.makePayload(request: request, interaction: servedInteraction)
        else {
            client?.urlProtocol(self, didFailWithError: URLError(.resourceUnavailable))
            return
        }

        if let task {
            DiagnosticSDKNetworkHooks.markTask(task, asReplayedFromRecordingWithID: servedInteraction.id)
        }
        Self.deliveryService.deliver(payload: payload, via: self)
    }

    override func stopLoading() {}

    private func keptInteraction(of taskMatch: ReplayTaskMatch?) -> NetworkInteraction? {
        guard let keptInteraction = taskMatch?.interaction else { return nil }
        ReplayServeJournal.shared.recordServing(ofInteractionID: keptInteraction.id)
        return keptInteraction
    }

    private static var isReplayRunning: Bool {
        DiagnosticRuntimeState.isRunning.value && ReplayStateMirror.current.value.isReplayActive
    }

    private static func liveDescription(of request: URLRequest) -> ReplayRequestDescription? {
        guard request.url?.usesHTTPScheme == true else { return nil }
        return ReplayRequestDescription(liveRequest: request)
    }

    private static func replayedInteraction(
        for liveDescription: ReplayRequestDescription,
        servedCountsByInteractionID: [String: Int]
    ) -> NetworkInteraction? {
        let replayState = ReplayStateMirror.current.value
        guard DiagnosticRuntimeState.isRunning.value, replayState.isReplayActive else { return nil }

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

private final class ReplayTaskMatch {
    let liveDescription: ReplayRequestDescription
    let interaction: NetworkInteraction

    init(liveDescription: ReplayRequestDescription, interaction: NetworkInteraction) {
        self.liveDescription = liveDescription
        self.interaction = interaction
    }
}

private enum ReplayTaskMatchStore {
    private static var matchKey: UInt8 = 0

    static func setMatch(_ match: ReplayTaskMatch, of task: URLSessionTask) {
        objc_setAssociatedObject(task, &matchKey, match, .OBJC_ASSOCIATION_RETAIN)
    }

    static func match(of task: URLSessionTask) -> ReplayTaskMatch? {
        objc_getAssociatedObject(task, &matchKey) as? ReplayTaskMatch
    }
}
