import Foundation
import CryptoKit
import CommonCrypto

enum TraceEncryptionService {
    static let currentFormatVersion = 2
    static let passwordKeyDerivationName = "PBKDF2-SHA256"
    static let passwordKeyDerivationIterations = 600_000
    static let acceptedPasswordKeyDerivationIterations = 100_000...10_000_000

    private static let legacyFormatVersion = 1
    private static let saltLength = 16
    private static let keyByteCount = 32
    private static let legacyHKDFInfo = Data("com.diagnosticsdk.trace-encryption".utf8)

    static func encryptTraceJSON(_ plainJSONData: Data, password: String) throws -> SecureTraceWrapper {
        let normalizedPassword = try requireNonEmpty(password)
        let salt = randomSalt()
        let key = try passwordDerivedKey(
            password: normalizedPassword,
            salt: salt,
            iterations: passwordKeyDerivationIterations
        )
        let sealedBox = try AES.GCM.seal(plainJSONData, using: key)

        guard let combined = sealedBox.combined else {
            throw TraceEncryptionServiceError.combinedCiphertextUnavailable
        }

        return SecureTraceWrapper(
            isEncrypted: true,
            version: currentFormatVersion,
            keyDerivation: passwordKeyDerivationName,
            keyDerivationIterations: passwordKeyDerivationIterations,
            salt: salt.base64EncodedString(),
            encryptedData: combined.base64EncodedString(),
            sdkVersion: DiagnosticSDKVersion.current
        )
    }

    static func decryptWrappedTrace(_ wrapper: SecureTraceWrapper, password: String) throws -> Data {
        guard wrapper.isEncrypted else {
            throw TraceEncryptionServiceError.wrapperNotEncrypted
        }

        let normalizedPassword = try requireNonEmpty(password)

        guard let saltData = Data(base64Encoded: wrapper.salt) else {
            throw TraceEncryptionServiceError.invalidSaltEncoding
        }

        guard let encryptedData = Data(base64Encoded: wrapper.encryptedData) else {
            throw TraceEncryptionServiceError.invalidEncryptedDataEncoding
        }

        let key = try decryptionKey(for: wrapper, password: normalizedPassword, salt: saltData)

        do {
            let sealedBox = try AES.GCM.SealedBox(combined: encryptedData)
            return try AES.GCM.open(sealedBox, using: key)
        } catch {
            throw TraceEncryptionServiceError.decryptionFailed
        }
    }

    private static func requireNonEmpty(_ password: String) throws -> String {
        let normalizedPassword = password.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedPassword.isEmpty else {
            throw TraceEncryptionServiceError.emptyPassword
        }
        return normalizedPassword
    }

    private static func decryptionKey(for wrapper: SecureTraceWrapper, password: String, salt: Data) throws -> SymmetricKey {
        switch wrapper.version ?? legacyFormatVersion {
        case legacyFormatVersion:
            return legacyHKDFKey(password: password, salt: salt)
        case currentFormatVersion:
            guard wrapper.keyDerivation == passwordKeyDerivationName,
                  let iterations = wrapper.keyDerivationIterations,
                  acceptedPasswordKeyDerivationIterations.contains(iterations) else {
                throw TraceEncryptionServiceError.invalidKeyDerivation
            }
            return try passwordDerivedKey(password: password, salt: salt, iterations: iterations)
        default:
            throw TraceEncryptionServiceError.unsupportedFormatVersion
        }
    }

    private static func randomSalt() -> Data {
        Data((0..<saltLength).map { _ in UInt8.random(in: 0...255) })
    }

    private static func passwordDerivedKey(password: String, salt: Data, iterations: Int) throws -> SymmetricKey {
        let passwordData = Data(password.precomposedStringWithCanonicalMapping.utf8)
        var derivedKey = [UInt8](repeating: 0, count: keyByteCount)
        let status = passwordData.withUnsafeBytes { passwordBuffer in
            salt.withUnsafeBytes { saltBuffer in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    passwordBuffer.bindMemory(to: CChar.self).baseAddress,
                    passwordBuffer.count,
                    saltBuffer.bindMemory(to: UInt8.self).baseAddress,
                    saltBuffer.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    UInt32(iterations),
                    &derivedKey,
                    derivedKey.count
                )
            }
        }
        guard status == kCCSuccess else {
            throw TraceEncryptionServiceError.keyDerivationFailed
        }
        return SymmetricKey(data: derivedKey)
    }

    private static func legacyHKDFKey(password: String, salt: Data) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: Data(password.utf8)),
            salt: salt,
            info: legacyHKDFInfo,
            outputByteCount: keyByteCount
        )
    }
}

enum TraceEncryptionServiceError: LocalizedError {
    case emptyPassword
    case wrapperNotEncrypted
    case invalidSaltEncoding
    case invalidEncryptedDataEncoding
    case invalidKeyDerivation
    case unsupportedFormatVersion
    case keyDerivationFailed
    case combinedCiphertextUnavailable
    case decryptionFailed

    var errorDescription: String? {
        switch self {
        case .emptyPassword:
            return "Password cannot be empty."
        case .wrapperNotEncrypted:
            return "File is not marked as encrypted."
        case .invalidSaltEncoding:
            return "Encrypted file has an invalid salt value."
        case .invalidEncryptedDataEncoding:
            return "Encrypted file has an invalid payload value."
        case .invalidKeyDerivation:
            return "Encrypted file has invalid key derivation settings."
        case .unsupportedFormatVersion:
            return "This file was encrypted by a newer version of DiagnosticSDK."
        case .keyDerivationFailed:
            return "Unable to derive the encryption key."
        case .combinedCiphertextUnavailable:
            return "Unable to produce encrypted payload."
        case .decryptionFailed:
            return "Unable to decrypt payload. Password may be incorrect or file may be corrupted."
        }
    }
}
