import Foundation

public struct ReplayMockPayload {
    public let response: HTTPURLResponse
    public let bodyData: Data?

    public init(response: HTTPURLResponse, bodyData: Data?) {
        self.response = response
        self.bodyData = bodyData
    }
}

public final class ReplayResponseFactory {
    private static let transportHeaderNames: Set<String> = [
        "content-encoding", "content-length", "transfer-encoding", "connection", "keep-alive"
    ]

    public init() {}

    public static func canReplay(_ interaction: NetworkInteraction) -> Bool {
        ReplayRecordingAvailability(of: interaction).isReplayable
    }

    public func makePayload(for request: URLRequest, from interaction: NetworkInteraction) -> ReplayMockPayload? {
        guard let responseURL = interaction.response?.finalURL.flatMap(URL.init(string:)) ?? request.url else { return nil }

        let statusCode = interaction.response?.status ?? 200
        let bodyData = interaction.response?.bodyData
        guard
            let response = HTTPURLResponse(
                url: responseURL,
                statusCode: statusCode,
                httpVersion: "HTTP/1.1",
                headerFields: Self.replayedHeaders(from: interaction.response?.headers, bodyData: bodyData)
            )
        else {
            return nil
        }

        return ReplayMockPayload(response: response, bodyData: bodyData)
    }

    private static func replayedHeaders(from recordedHeaders: [String: String]?, bodyData: Data?) -> [String: String] {
        guard let recordedHeaders, !recordedHeaders.isEmpty else {
            return inferredHeaders(for: bodyData)
        }
        var headers = recordedHeaders.filter { !transportHeaderNames.contains($0.key.lowercased()) }
        headers["Content-Length"] = String(bodyData?.count ?? 0)
        return headers
    }

    private static func inferredHeaders(for bodyData: Data?) -> [String: String] {
        var headers = ["Content-Length": String(bodyData?.count ?? 0)]
        headers["Content-Type"] = NetworkContentType.inferredContentType(of: bodyData)
        return headers
    }
}
