import Foundation

enum ReplayRecordingAvailability: Equatable {
    case replayable
    case noResponse
    case missingResponseHeaders
    case incompleteResponseBody
    case unsupportedResponseBody

    init(of interaction: NetworkInteraction) {
        guard let response = interaction.response else {
            self = .noResponse
            return
        }
        guard let headers = response.headers, !headers.isEmpty else {
            self = response.errorDescription == nil ? .missingResponseHeaders : .noResponse
            return
        }
        if response.bodyEncoding == nil, response.bodyBase64 != nil {
            let isJSONBody = NetworkContentType.isJSON(NetworkContentType.contentTypeHeader(in: headers))
            self = isJSONBody ? .replayable : .unsupportedResponseBody
            return
        }
        let isBodyComplete = response.isBodyTruncated != true && response.bodyOmission == nil
        self = isBodyComplete ? .replayable : .incompleteResponseBody
    }

    var isReplayable: Bool {
        self == .replayable
    }
}
