import Foundation
import UIKit

// MARK: - Session Root

/// The root object representing a complete diagnostic tracing session.
public struct SessionTrace: Codable {
    public let sessionId: String
    public let startedAt: Date
    public internal(set) var metadata: TraceMetadata
    public var screens: [ScreenNode]
    public var responseOverrides: [String: ReplayResponseOverride]?
    
    public init() {
        self.sessionId = UUID().uuidString
        self.startedAt = Date()
        self.metadata = TraceMetadata.current()
        self.screens = []
    }
}

// MARK: - Device Metadata

/// Device and application context for the captured session.
public struct TraceMetadata: Codable {
    public static let unavailableValue = "-"

    public let appName: String?
    public let appVersion: String
    public let appBuild: String?
    public let bundleIdentifier: String?
    public let osVersion: String
    public let deviceModel: String
    public let isSimulator: Bool?
    public let language: String?
    public let timeZone: String?
    public let buildConfiguration: String?
    public internal(set) var environmentName: String?
    public let sdkVersion: String?
    
    /// Generates metadata based on current device and bundle information.
    public static func current() -> TraceMetadata {
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? unavailableValue
        let osVersion = UIDevice.current.systemVersion
        
        // Hardware identifier (for example, "iPhone14,2").
        var systemInfo = utsname()
        uname(&systemInfo)
        let modelCode = withUnsafePointer(to: &systemInfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { ptr in String(validatingUTF8: ptr) }
        } ?? UIDevice.current.model
        
        let simulatorModelIdentifier = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"]
        return TraceMetadata(
            appName: Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String,
            appVersion: appVersion,
            appBuild: Bundle.main.infoDictionary?["CFBundleVersion"] as? String,
            bundleIdentifier: Bundle.main.bundleIdentifier,
            osVersion: osVersion,
            deviceModel: simulatorModelIdentifier ?? modelCode,
            isSimulator: simulatorModelIdentifier != nil,
            language: Locale.preferredLanguages.first,
            timeZone: TimeZone.current.identifier,
            buildConfiguration: compiledBuildConfiguration,
            environmentName: DiagnosticConfiguration.current.environmentName,
            sdkVersion: DiagnosticSDKVersion.current
        )
    }

    private static var compiledBuildConfiguration: String {
#if DEBUG
        return "Debug"
#else
        return "Release"
#endif
    }
}

// MARK: - Screen Tracking

/// Represents an active screen.
/// Implemented as a reference type to support in-place interaction appends.
public final class ScreenNode: Codable {
    public let id: String
    public let name: String
    public let enteredAt: Date
    public var exitedAt: Date?
    public var networkInteractions: [NetworkInteraction]
    
    public init(name: String) {
        self.id = UUID().uuidString
        self.name = name
        self.enteredAt = Date()
        self.networkInteractions = []
    }

    init(copying screen: ScreenNode, networkInteractions: [NetworkInteraction]) {
        self.id = screen.id
        self.name = screen.name
        self.enteredAt = screen.enteredAt
        self.exitedAt = screen.exitedAt
        self.networkInteractions = networkInteractions
    }
}

// MARK: - Network Tracking

/// Represents a single HTTP request/response lifecycle.
public struct NetworkInteraction: Codable {
    public let id: String
    public let startedAt: Date
    public var durationMs: Int?
    /// Screen that was active when the request started (same semantics as `RequestModel.screenName`).
    public let screenName: String?
    public let request: RequestDetails
    public var response: ResponseDetails?
    public var timing: NetworkTiming?
    
    public init(
        id: String = UUID().uuidString,
        request: RequestDetails,
        screenName: String? = nil,
        startedAt: Date = Date()
    ) {
        self.id = id
        self.startedAt = startedAt
        self.request = request
        self.screenName = screenName
    }
}

extension NetworkInteraction {
    func replacing(request: RequestDetails, response: ResponseDetails?) -> NetworkInteraction {
        var interaction = NetworkInteraction(id: id, request: request, screenName: screenName, startedAt: startedAt)
        interaction.durationMs = durationMs
        interaction.response = response
        interaction.timing = timing
        return interaction
    }
}

/// Details of the outgoing HTTP request.
public struct RequestDetails: Codable {
    public let url: String
    public let method: String
    public let headers: [String: String]?
    public let bodyBase64: String?
    public let bodySizeBytes: Int
    public let bodyEncoding: CapturedBodyEncoding?
    public let bodyCaptureLimitBytes: Int?
    public let bodyOmission: CapturedBodyOmission?
    public let bodyFingerprint: String?
    
    public init(
        url: String,
        method: String,
        headers: [String: String]?,
        bodyBase64: String?,
        bodySizeBytes: Int,
        bodyEncoding: CapturedBodyEncoding? = nil,
        bodyCaptureLimitBytes: Int? = nil,
        bodyOmission: CapturedBodyOmission? = nil,
        bodyFingerprint: String? = nil
    ) {
        self.url = url
        self.method = method
        self.headers = headers
        self.bodyBase64 = bodyBase64
        self.bodySizeBytes = bodySizeBytes
        self.bodyEncoding = bodyEncoding
        self.bodyCaptureLimitBytes = bodyCaptureLimitBytes
        self.bodyOmission = bodyOmission
        self.bodyFingerprint = bodyFingerprint
    }
}

/// Details of the incoming HTTP response.
public struct ResponseDetails: Codable {
    public let status: Int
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
        status: Int,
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
        self.status = status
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

extension ResponseDetails {

    static let interruptedCaptureErrorDescription = "Capture stopped before the response was received"

    static func interruptedCapture() -> ResponseDetails {
        ResponseDetails(
            status: 0,
            headers: nil,
            bodyBase64: nil,
            bodySizeBytes: 0,
            errorDescription: interruptedCaptureErrorDescription
        )
    }

    var isInterruptedCapture: Bool {
        errorDescription == Self.interruptedCaptureErrorDescription
    }
}
