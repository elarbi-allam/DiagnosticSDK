import Foundation

enum TraceSessionFileLoader {
    enum TraceFileContent<PlainContent> {
        case plain(PlainContent)
        case encrypted(SecureTraceWrapper)
    }

    typealias DecodedTraceContent = TraceFileContent<SessionTrace>
    typealias InspectedTraceContent = TraceFileContent<SessionTraceOutline>

    /// Decodes a trace file into either plain session content or encrypted wrapper metadata.
    static func decodeTraceContent(from fileURL: URL) throws -> DecodedTraceContent {
        try content(of: fileURL, decodingPlainContentWith: SessionTraceJSONCodec.decode(from:))
    }

    static func inspectTraceContent(from fileURL: URL) throws -> InspectedTraceContent {
        try content(of: fileURL, decodingPlainContentWith: SessionTraceOutline.decode(from:))
    }

    static func decodePlainTrace(from fileURL: URL) throws -> SessionTrace {
        do {
            return try SessionTraceJSONCodec.decode(from: try readTraceFile(at: fileURL))
        } catch let error as TraceSessionFileLoaderError {
            throw error
        } catch {
            throw TraceSessionFileLoaderError.unsupportedFormat
        }
    }

    private static func content<PlainContent>(
        of fileURL: URL,
        decodingPlainContentWith decodePlainContent: (Data) throws -> PlainContent
    ) throws -> TraceFileContent<PlainContent> {
        let data = try readTraceFile(at: fileURL)
        let looksEncrypted = looksLikeEncryptedWrapper(data)
        if looksEncrypted, let wrapper = encryptedWrapper(from: data) {
            return .encrypted(wrapper)
        }
        if let plainContent = try? decodePlainContent(data) {
            return .plain(plainContent)
        }
        if !looksEncrypted, let wrapper = encryptedWrapper(from: data) {
            return .encrypted(wrapper)
        }
        throw TraceSessionFileLoaderError.unsupportedFormat
    }

    private static func readTraceFile(at fileURL: URL) throws -> Data {
        do {
            return try Data(contentsOf: fileURL, options: [.mappedIfSafe])
        } catch {
            throw TraceSessionFileLoaderError.fileReadFailed
        }
    }

    private static let encryptedWrapperMarker = Data(#""isEncrypted""#.utf8)
    private static let encryptedWrapperMarkerSearchLength = 1024

    private static func looksLikeEncryptedWrapper(_ data: Data) -> Bool {
        data.prefix(encryptedWrapperMarkerSearchLength).range(of: encryptedWrapperMarker) != nil
            || data.suffix(encryptedWrapperMarkerSearchLength).range(of: encryptedWrapperMarker) != nil
    }

    private static func encryptedWrapper(from data: Data) -> SecureTraceWrapper? {
        guard let wrapper = try? JSONDecoder().decode(SecureTraceWrapper.self, from: data), wrapper.isEncrypted else {
            return nil
        }
        return wrapper
    }

    /// Loads a `SessionTrace` from disk, using `password` when the file is encrypted.
    /// - Throws: `TraceSessionFileLoaderError.passwordRequired` when the file is encrypted and `password` is nil or blank after trimming.
    static func loadTrace(from fileURL: URL, password: String?) throws -> SessionTrace {
        switch try decodeTraceContent(from: fileURL) {
        case .plain(let trace):
            return trace
        case .encrypted(let wrapper):
            let trimmed = password?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !trimmed.isEmpty else {
                throw TraceSessionFileLoaderError.passwordRequired
            }
            return try decryptSession(wrapper: wrapper, password: trimmed)
        }
    }

    static func decryptSession(wrapper: SecureTraceWrapper, password: String) throws -> SessionTrace {
        let decryptedData: Data
        do {
            decryptedData = try TraceEncryptionService.decryptWrappedTrace(wrapper, password: password)
        } catch let error as TraceEncryptionServiceError {
            switch error {
            case .invalidSaltEncoding, .invalidEncryptedDataEncoding, .wrapperNotEncrypted, .invalidKeyDerivation:
                throw TraceSessionFileLoaderError.invalidEncryptedFile
            case .unsupportedFormatVersion:
                throw TraceSessionFileLoaderError.newerEncryptionFormat
            case .emptyPassword, .decryptionFailed, .combinedCiphertextUnavailable, .keyDerivationFailed:
                throw TraceSessionFileLoaderError.wrongPasswordOrCorruptedFile
            }
        } catch {
            throw TraceSessionFileLoaderError.wrongPasswordOrCorruptedFile
        }
        
        do {
            return try SessionTraceJSONCodec.decode(from: decryptedData)
        } catch {
            throw TraceSessionFileLoaderError.invalidEncryptedFile
        }
    }
    
    /// Flat index for resolving full `NetworkInteraction` payloads in the inspector (not the lightweight snapshot rows).
    static func interactionIndex(from trace: SessionTrace) -> [String: NetworkInteraction] {
        var index: [String: NetworkInteraction] = [:]
        index.reserveCapacity(trace.screens.reduce(0) { $0 + $1.networkInteractions.count })
        for screen in trace.screens {
            for interaction in screen.networkInteractions {
                index[interaction.id] = interaction
            }
        }
        return index
    }
}

struct SessionTraceOutline: Decodable {
    private struct ScreenOutline: Decodable {
        let networkInteractions: [InteractionOutline]
    }

    private struct InteractionOutline: Decodable {
        let id: String
    }

    private let screens: [ScreenOutline]

    static func decode(from data: Data) throws -> SessionTraceOutline {
        try JSONDecoder().decode(SessionTraceOutline.self, from: data)
    }
}
