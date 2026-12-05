import Foundation

enum ReplayDelivery {
    case response(ReplayMockPayload)
    case networkFailure(NSError, delay: TimeInterval)
}

final class ReplayDeliveryService {
    private let responseFactory: ReplayResponseFactory

    init(responseFactory: ReplayResponseFactory = ReplayResponseFactory()) {
        self.responseFactory = responseFactory
    }

    func makeDelivery(
        request: URLRequest,
        interaction: NetworkInteraction
    ) -> ReplayDelivery? {
        if ReplayRecordingAvailability(of: interaction) == .replayableNetworkFailure,
           let response = interaction.response,
           let networkError = response.networkError {
            return .networkFailure(
                networkError.replayedError(localizedDescription: response.errorDescription),
                delay: TimeInterval(interaction.durationMs ?? 0) / 1000
            )
        }
        return responseFactory.makePayload(for: request, from: interaction).map(ReplayDelivery.response)
    }

    func deliver(
        payload: ReplayMockPayload,
        via protocolHandler: URLProtocol
    ) {
        protocolHandler.client?.urlProtocol(protocolHandler, didReceive: payload.response, cacheStoragePolicy: .notAllowed)
        if let bodyData = payload.bodyData {
            protocolHandler.client?.urlProtocol(protocolHandler, didLoad: bodyData)
        }
        protocolHandler.client?.urlProtocolDidFinishLoading(protocolHandler)
    }
}
