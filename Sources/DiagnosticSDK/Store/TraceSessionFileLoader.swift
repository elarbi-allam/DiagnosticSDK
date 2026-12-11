import Foundation

enum TraceSessionFileLoader {
    enum DecodedTraceContent {
        case plain(SessionTrace)
        case encrypted(SecureTraceWrapper)
    }
    
    /// Decodes a trace file into either plain session content or encrypted wrapper metadata.
    static func decodeTraceContent(from fileURL: URL) throws -> DecodedTraceContent {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL, options: [.mappedIfSafe])
        } catch {
            throw TraceSessionFileLoaderError.fileReadFailed
        }
        
        let looksEncrypted = looksLikeEncryptedWrapper(data)
        if looksEncrypted, let wrapper = encryptedWrapper(from: data) {
            return .encrypted(wrapper)
        }
        if let trace = try? SessionTraceJSONCodec.decode(from: data) {
            return .plain(trace)
        }
        if !looksEncrypted, let wrapper = encryptedWrapper(from: data) {
            return .encrypted(wrapper)
        }
        throw TraceSessionFileLoaderError.unsupportedFormat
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
