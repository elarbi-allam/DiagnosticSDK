import Foundation

protocol NetworkTrafficRecording: AnyObject {
    func recordStart(of pendingCapture: PendingNetworkCapture)

    func record(
        _ completedCapture: CompletedNetworkCapture,
        response: URLResponse?,
        responseBody: Data?,
        receivedResponseByteCount: Int,
        error: Error?,
        replayedRecordingID: String?
    )

    func recordLateMetrics(_ metrics: TaskMetricsSnapshot, for timingContext: FinishedCaptureTimingContext)

    func interruptPendingCaptures()
}

final class NetworkTrafficRecorder: NetworkTrafficRecording {

    private let store: NetworkStoreProtocol
    private let sessionStore: DiagnosticSessionStore
    private let processingQueue = DispatchQueue(label: "com.diagnosticsdk.traffic.processing", qos: .utility)
    private var requestModelsByCaptureId: [String: RequestModel] = [:]

    init(store: NetworkStoreProtocol, sessionStore: DiagnosticSessionStore = .shared) {
        self.store = store
        self.sessionStore = sessionStore
    }

    func recordStart(of pendingCapture: PendingNetworkCapture) {
        processingQueue.async { [weak self] in
            guard let self else { return }
            let requestModel = Self.makeRequestModel(of: pendingCapture)
            self.requestModelsByCaptureId[pendingCapture.id] = requestModel
            self.sessionStore.beginInteraction(NetworkInteractionStart(
                id: pendingCapture.id,
                startedAt: pendingCapture.startDate,
                requestModel: requestModel,
                screenName: pendingCapture.screenName,
                screenVisitId: pendingCapture.screenVisitId
            ))
        }
    }

    private static func makeRequestModel(of pendingCapture: PendingNetworkCapture) -> RequestModel {
        NetworkEventBuilder.makeRequestModel(
            from: pendingCapture.request,
            screenName: pendingCapture.screenName,
            screenVisitId: pendingCapture.screenVisitId
        )
    }

    func record(
        _ completedCapture: CompletedNetworkCapture,
        response: URLResponse?,
        responseBody: Data?,
        receivedResponseByteCount: Int,
        error: Error?,
        replayedRecordingID: String?
    ) {
        processingQueue.async { [weak self, store, sessionStore] in
            let pendingCapture = completedCapture.pendingCapture
            let requestModel = self?.requestModelsByCaptureId.removeValue(forKey: pendingCapture.id)
                ?? Self.makeRequestModel(of: pendingCapture)
            let timing = NetworkTimingBuilder.makeTiming(
                startUptime: pendingCapture.startUptime,
                transferEndUptime: completedCapture.transferEndUptime,
                metrics: completedCapture.metrics,
                deliveringURLProtocolName: completedCapture.deliveringURLProtocolName
            )
            var event = NetworkEventBuilder.build(
                request: pendingCapture.request,
                requestModel: requestModel,
                response: response,
                data: responseBody,
                receivedByteCount: receivedResponseByteCount,
                captureId: pendingCapture.id,
                startedAt: pendingCapture.startDate,
                timing: timing,
                error: error
            )
            event.isMocked = replayedRecordingID != nil
            event.replayedRecordingID = replayedRecordingID

            sessionStore.save(event: event)
            store.save(event: event)
        }
    }

    func recordLateMetrics(_ metrics: TaskMetricsSnapshot, for timingContext: FinishedCaptureTimingContext) {
        processingQueue.async { [sessionStore] in
            let timing = NetworkTimingBuilder.makeTiming(
                startUptime: timingContext.startUptime,
                transferEndUptime: timingContext.transferEndUptime,
                metrics: metrics,
                deliveringURLProtocolName: timingContext.deliveringURLProtocolName
            )
            sessionStore.updateTiming(timing, forInteractionId: timingContext.captureId)
        }
    }

    func interruptPendingCaptures() {
        processingQueue.async { [weak self] in
            self?.requestModelsByCaptureId.removeAll()
        }
        sessionStore.interruptPendingInteractions()
    }
}
