import Foundation

enum ReplayRecordingAvailability: Equatable {
    case replayable
    case replayableNetworkFailure
    case noResponse
    case cancelledByApplication
    case missingResponseHeaders
    case responseBodyOverCaptureLimit(bodySizeBytes: Int, captureLimitBytes: Int?)
    case responseBodyDroppedForMemoryBudget
    case responseBodyNotObservable
    case binaryResponseBodyNotCaptured(isImage: Bool)

    init(of interaction: NetworkInteraction) {
        guard let response = interaction.response, !response.isInterruptedCapture else {
            self = .noResponse
            return
        }
        guard let headers = response.headers, !headers.isEmpty else {
            self = Self.availability(ofResponseWithoutHeaders: response)
            return
        }
        let contentType = NetworkContentType.contentTypeHeader(in: headers)
        let isImageBody = NetworkContentType.kind(ofDeclaredContentType: contentType) == .image
        switch response.bodyOmission {
        case .memoryBudget:
            self = .responseBodyDroppedForMemoryBudget
        case .notObservableForTaskType:
            self = .responseBodyNotObservable
        case .binaryContent:
            self = .binaryResponseBodyNotCaptured(isImage: isImageBody)
        case .sizeLimitExceeded:
            self = .responseBodyOverCaptureLimit(bodySizeBytes: response.bodySizeBytes, captureLimitBytes: response.bodyCaptureLimitBytes)
        case nil where response.bodyEncoding == nil && response.bodyBase64 != nil && !NetworkContentType.isJSON(contentType):
            self = .binaryResponseBodyNotCaptured(isImage: isImageBody)
        case nil:
            self = .replayable
        }
    }

    var isReplayable: Bool {
        self == .replayable || self == .replayableNetworkFailure
    }

    private static func availability(ofResponseWithoutHeaders response: ResponseDetails) -> ReplayRecordingAvailability {
        if let networkError = response.networkError {
            return networkError.isCancellation ? .cancelledByApplication : .replayableNetworkFailure
        }
        return response.errorDescription == nil ? .missingResponseHeaders : .noResponse
    }
}
