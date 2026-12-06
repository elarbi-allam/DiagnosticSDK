import Foundation

public struct ResponseModel: Codable {
    public let statusCode: Int
    public let headers: [String: String]?
    public let bodyBase64: String?
    public let bodySizeBytes: Int
    public let errorDescription: String?
    public let bodyEncoding: CapturedBodyEncoding?
    public let bodyCaptureLimitBytes: Int?
    public let bodyOmission: CapturedBodyOmission?
    public let networkError: CapturedNetworkError?
    public let finalURL: String?
    
    public init(
        statusCode: Int,
        headers: [String: String]?,
        bodyBase64: String?,
        bodySizeBytes: Int,
        errorDescription: String?,
        bodyEncoding: CapturedBodyEncoding? = nil,
        bodyCaptureLimitBytes: Int? = nil,
        bodyOmission: CapturedBodyOmission? = nil,
        networkError: CapturedNetworkError? = nil,
        finalURL: String? = nil
    ) {
        self.statusCode = statusCode
        self.headers = headers
        self.bodyBase64 = bodyBase64
        self.bodySizeBytes = bodySizeBytes
        self.errorDescription = errorDescription
        self.bodyEncoding = bodyEncoding
        self.bodyCaptureLimitBytes = bodyCaptureLimitBytes
        self.bodyOmission = bodyOmission
        self.networkError = networkError
        self.finalURL = finalURL
    }
}
