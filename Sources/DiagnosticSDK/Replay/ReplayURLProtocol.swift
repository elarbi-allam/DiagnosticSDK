import Foundation

#if canImport(DiagnosticSDKObjC)
import DiagnosticSDKObjC
#endif

@objc(DiagnosticReplayURLProtocol)
final class ReplayURLProtocol: URLProtocol {

    private static let deliveryService = ReplayDeliveryService()
    private static let networkRelaySession = DiagnosticInternalSessionFactory.makeNetworkRelaySession()

    private var networkRelayTask: URLSessionDataTask?
    private var networkFailureDeliveryTimer: Timer?

    override class func canInit(with request: URLRequest) -> Bool {
        guard hasReplayCandidates(for: request), let liveDescription = liveDescription(of: request) else { return false }
        return replayedInteraction(
            for: liveDescription,
            servedCountsByInteractionID: ReplayServeJournal.shared.servedCountsByInteractionID
        ) != nil
    }

    override class func canInit(with task: URLSessionTask) -> Bool {
        guard let taskRequest = task.originalRequest ?? task.currentRequest, hasReplayCandidates(for: taskRequest),
              let liveDescription = liveDescription(of: requestIncludingUploadBody(taskRequest, of: task)) else {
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
        guard
            let servedInteraction = servedInteraction(),
            let delivery = Self.deliveryService.makeDelivery(request: request, interaction: servedInteraction)
        else {
            relayToNetwork()
            return
        }

        if let loadingTask {
            DiagnosticSDKNetworkHooks.markTask(loadingTask, asReplayedFromRecordingWithID: servedInteraction.id)
        }
        switch delivery {
        case .response(let payload):
            Self.deliveryService.deliver(payload: payload, via: self)
        case .networkFailure(let error, let delay):
            deliverNetworkFailure(error, after: delay)
        }
    }

    private var loadingTask: URLSessionTask? {
        DiagnosticSDKNetworkHooks.task(of: self)
    }

    override func stopLoading() {
        networkFailureDeliveryTimer?.invalidate()
        networkFailureDeliveryTimer = nil
        networkRelayTask?.cancel()
        networkRelayTask = nil
    }

    private func servedInteraction() -> NetworkInteraction? {
        let loadingTask = loadingTask
        let taskMatch = loadingTask.flatMap(ReplayTaskMatchStore.match(of:))
        if let taskMatch, !ReplayStateMirror.current.value.matchingRules.servesMatchesInSequence {
            return keptInteraction(of: taskMatch)
        }
        let liveDescription = taskMatch?.liveDescription ?? Self.liveDescription(of: loadingTask.flatMap(Self.appRequest(of:)) ?? request)
        return liveDescription.flatMap { liveDescription in
            ReplayServeJournal.shared.recordServing { servedCounts in
                Self.replayedInteraction(for: liveDescription, servedCountsByInteractionID: servedCounts)
            }
        } ?? keptInteraction(of: taskMatch)
    }

    private func keptInteraction(of taskMatch: ReplayTaskMatch?) -> NetworkInteraction? {
        guard let keptInteraction = taskMatch?.interaction else { return nil }
        ReplayServeJournal.shared.recordServing(ofInteractionID: keptInteraction.id)
        return keptInteraction
    }

    private func deliverNetworkFailure(_ error: NSError, after delay: TimeInterval) {
        let deliveryTimer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.networkFailureDeliveryTimer = nil
            self.client?.urlProtocol(self, didFailWithError: error)
        }
        RunLoop.current.add(deliveryTimer, forMode: .common)
        networkFailureDeliveryTimer = deliveryTimer
    }

    private func relayToNetwork() {
        let relayedRequest = loadingTask.flatMap(Self.appRequest(of:)) ?? request
        let relayTask = Self.networkRelaySession.dataTask(with: relayedRequest) { [weak self] data, response, error in
            guard let self else { return }
            if let error {
                self.client?.urlProtocol(self, didFailWithError: error)
                return
            }
            if let response {
                self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            }
            if let data {
                self.client?.urlProtocol(self, didLoad: data)
            }
            self.client?.urlProtocolDidFinishLoading(self)
        }
        networkRelayTask = relayTask
        relayTask.resume()
    }

    private static var isReplayRunning: Bool {
        DiagnosticRuntimeState.isRunning.value && ReplayStateMirror.current.value.isReplayActive
    }

    private static func hasReplayCandidates(for request: URLRequest) -> Bool {
        guard isReplayRunning, request.url?.usesHTTPScheme == true, let liveEndpoint = ReplayEndpoint(liveRequest: request) else {
            return false
        }
        return ReplayMatchEngine.shared.hasEnabledCandidates(at: liveEndpoint, in: ReplayStateMirror.current.value)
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
