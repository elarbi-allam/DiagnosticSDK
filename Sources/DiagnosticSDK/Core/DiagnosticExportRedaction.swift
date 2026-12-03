import Foundation

public struct DiagnosticExportRedaction: Sendable, Equatable {
    public var headerNames: Set<String>
    public var queryParameterNames: Set<String>
    public var bodyFieldNames: Set<String>

    public init(headerNames: Set<String> = [], queryParameterNames: Set<String> = [], bodyFieldNames: Set<String> = []) {
        self.headerNames = headerNames
        self.queryParameterNames = queryParameterNames
        self.bodyFieldNames = bodyFieldNames
    }

    public var isEnabled: Bool {
        !headerNames.isEmpty || !queryParameterNames.isEmpty || !bodyFieldNames.isEmpty
    }

    public static let disabled = DiagnosticExportRedaction()

    public static let standard = DiagnosticExportRedaction(
        headerNames: [
            "authorization", "proxy-authorization", "cookie", "set-cookie", "x-api-key", "api-key",
            "x-auth-token", "x-access-token", "x-refresh-token", "x-csrf-token", "x-xsrf-token"
        ],
        queryParameterNames: [
            "access_token", "refresh_token", "id_token", "token", "password", "client_secret", "secret", "api_key", "key"
        ],
        bodyFieldNames: [
            "access_token", "refresh_token", "id_token", "token", "password", "client_secret", "secret", "api_key"
        ]
    )
}
