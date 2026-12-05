import Foundation

public struct ReplayResponseOverride: Codable, Equatable, Sendable {
    public let status: Int
    public let headers: [String: String]
    public let body: String?
    public let networkError: CapturedNetworkError?
    public let networkErrorDescription: String?

    public init(status: Int, headers: [String: String], body: String?) {
        self.status = status
        self.headers = headers
        self.body = body
        self.networkError = nil
        self.networkErrorDescription = nil
    }

    public init(networkError: CapturedNetworkError, networkErrorDescription: String? = nil) {
        self.status = 0
        self.headers = [:]
        self.body = nil
        self.networkError = networkError
        self.networkErrorDescription = networkErrorDescription
    }

    var replayedResponse: ResponseDetails {
        if let networkError {
            return ResponseDetails(
                status: 0,
                headers: nil,
                bodyBase64: nil,
                bodySizeBytes: 0,
                errorDescription: networkErrorDescription ?? networkError.replayedError(localizedDescription: nil).localizedDescription,
                networkError: networkError
            )
        }
        return ResponseDetails(
            status: status,
            headers: headers,
            bodyBase64: body,
            bodySizeBytes: body?.utf8.count ?? 0,
            errorDescription: nil,
            bodyEncoding: body == nil ? nil : .text
        )
    }
}

extension SessionTrace {

    var hasResponseOverrides: Bool {
        !(responseOverrides ?? [:]).isEmpty
    }

    func applyingResponseOverrides() -> SessionTrace {
        guard let responseOverrides, !responseOverrides.isEmpty else { return self }
        var replayedTrace = self
        replayedTrace.screens = screens.map { screen in
            ScreenNode(copying: screen, networkInteractions: screen.networkInteractions.map { interaction in
                guard let responseOverride = responseOverrides[interaction.id] else { return interaction }
                return interaction.replacing(request: interaction.request, response: responseOverride.replayedResponse)
            })
        }
        return replayedTrace
    }

    func settingResponseOverride(_ responseOverride: ReplayResponseOverride?, forInteractionID interactionID: String) -> SessionTrace {
        var updatedTrace = self
        var updatedOverrides = responseOverrides ?? [:]
        updatedOverrides[interactionID] = responseOverride
        updatedTrace.responseOverrides = updatedOverrides.isEmpty ? nil : updatedOverrides
        return updatedTrace
    }

    func removingResponseOverrides() -> SessionTrace {
        var originalTrace = self
        originalTrace.responseOverrides = nil
        return originalTrace
    }

    func interaction(withID interactionID: String) -> NetworkInteraction? {
        screens.lazy.flatMap(\.networkInteractions).first { $0.id == interactionID }
    }
}
