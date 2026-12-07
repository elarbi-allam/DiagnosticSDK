import Foundation

#if canImport(DiagnosticSDKObjC)
import DiagnosticSDKObjC
#endif

enum DiagnosticInternalSessionFactory {

    static func makeEphemeralSession() -> URLSession {
        makeSessionExcludedFromDiagnostics(configuration: .ephemeral)
    }

    static func makeNetworkRelaySession() -> URLSession {
        makeSessionExcludedFromDiagnostics(configuration: .default)
    }

    private static func makeSessionExcludedFromDiagnostics(configuration: URLSessionConfiguration) -> URLSession {
        configuration.protocolClasses = (configuration.protocolClasses ?? []).filter { protocolClass in
            ObjectIdentifier(protocolClass) != ObjectIdentifier(ReplayURLProtocol.self)
        }

        let session = URLSession(configuration: configuration)
        DiagnosticSDKNetworkHooks.excludeSessionFromCapture(session)
        return session
    }
}
