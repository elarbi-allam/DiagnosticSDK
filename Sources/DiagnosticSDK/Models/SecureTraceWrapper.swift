import Foundation

/// Container for encrypted trace exports.
public struct SecureTraceWrapper: Codable, Sendable, Equatable {
    public let isEncrypted: Bool
    public let version: Int?
    public let keyDerivation: String?
    public let keyDerivationIterations: Int?
    public let salt: String
    public let encryptedData: String
    public let sdkVersion: String?

    public init(
        isEncrypted: Bool,
        version: Int? = nil,
        keyDerivation: String? = nil,
        keyDerivationIterations: Int? = nil,
        salt: String,
        encryptedData: String,
        sdkVersion: String? = nil
    ) {
        self.isEncrypted = isEncrypted
        self.version = version
        self.keyDerivation = keyDerivation
        self.keyDerivationIterations = keyDerivationIterations
        self.salt = salt
        self.encryptedData = encryptedData
        self.sdkVersion = sdkVersion
    }
}
