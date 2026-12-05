import Foundation

enum NetworkEventBuilder {

    static func build(
        request: URLRequest,
        response: URLResponse?,
        data: Data?,
        receivedByteCount: Int? = nil,
        captureId: String,
        startedAt: Date,
        timing: NetworkTiming,
        screenName: String?,
        screenVisitId: Int?,
        error: Error? = nil
    ) -> NetworkEvent {
        let requestModel = makeRequestModel(from: request, screenName: screenName, screenVisitId: screenVisitId)

        let httpResponse = response as? HTTPURLResponse
        let responseHeaders = httpResponse?.allHeaderFields as? [String: String] ?? [:]
        let responseBody = CapturedBody(
            data: data,
            receivedByteCount: receivedByteCount,
            contentType: NetworkContentType.contentTypeHeader(in: responseHeaders) ?? response?.mimeType
        )

        let responseModel = ResponseModel(
            statusCode: httpResponse?.statusCode ?? 0,
            headers: responseHeaders,
            bodyBase64: responseBody.storedValue,
            bodySizeBytes: responseBody.sizeBytes,
            errorDescription: error?.localizedDescription,
            bodyEncoding: responseBody.encoding,
            isBodyTruncated: responseBody.isTruncated ? true : nil,
            bodyOmission: responseBody.omission,
            networkError: CapturedNetworkError(capturing: error),
            finalURL: finalURL(of: httpResponse, requestedURL: request.url)
        )

        return NetworkEvent(
            request: requestModel,
            response: responseModel,
            timestamp: Date(),
            durationMs: timing.preferredDurationMs,
            captureId: captureId,
            startedAt: startedAt,
            timing: timing
        )
    }

    private static func finalURL(of response: HTTPURLResponse?, requestedURL: URL?) -> String? {
        guard let responseURL = response?.url, responseURL != requestedURL else { return nil }
        return responseURL.absoluteString
    }

    static func makeRequestModel(from request: URLRequest, screenName: String?, screenVisitId: Int?) -> RequestModel {
        let requestHeaders = request.allHTTPHeaderFields ?? [:]
        let requestContentType = NetworkContentType.contentTypeHeader(in: requestHeaders)
        let requestBody = CapturedBody(data: request.httpBody, contentType: requestContentType)
        let requestBodyFingerprint = request.httpBody.flatMap { body in
            RequestBodyFingerprint.isRecorded(for: requestBody) ? RequestBodyFingerprint.make(of: body, contentType: requestContentType) : nil
        }

        return RequestModel(
            url: request.url?.absoluteString ?? "",
            method: request.httpMethod ?? "UNKNOWN",
            headers: requestHeaders,
            body: requestBody.storedValue,
            screenName: screenName,
            screenVisitId: screenVisitId,
            bodySizeBytes: requestBody.sizeBytes,
            bodyEncoding: requestBody.encoding,
            isBodyTruncated: requestBody.isTruncated ? true : nil,
            bodyOmission: requestBody.omission,
            bodyFingerprint: requestBodyFingerprint
        )
    }
}
