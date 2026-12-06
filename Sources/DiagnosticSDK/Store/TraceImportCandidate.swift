import Foundation

enum TraceImportError: LocalizedError, Equatable {
    case notADiagnosticTrace

    var errorDescription: String? {
        switch self {
        case .notADiagnosticTrace:
            return "This file is not a DiagnosticSDK trace."
        }
    }
}

struct TraceImportCandidate: Equatable {
    static let sizeConfirmationThresholdByteCount: Int64 = 200 * 1_024 * 1_024

    let sourceURL: URL
    let byteCount: Int64

    var requiresSizeConfirmation: Bool {
        byteCount > Self.sizeConfirmationThresholdByteCount
    }

    var sizeConfirmationMessage: String {
        "This trace is \(CapturedBodyPresentation.formattedByteCount(Int(byteCount))). Opening it may be slow and use a lot of memory."
    }

    static func inspect(fileAt sourceURL: URL) throws -> TraceImportCandidate {
        let byteCount = Int64(try sourceURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        let fileHandle = try FileHandle(forReadingFrom: sourceURL)
        defer { try? fileHandle.close() }
        let leadingBytes = try fileHandle.read(upToCount: 512) ?? Data()
        guard startsWithJSONObject(leadingBytes) else { throw TraceImportError.notADiagnosticTrace }
        return TraceImportCandidate(sourceURL: sourceURL, byteCount: byteCount)
    }

    private static func startsWithJSONObject(_ leadingBytes: Data) -> Bool {
        let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]
        let whitespaceBytes: Set<UInt8> = [0x20, 0x09, 0x0A, 0x0D]
        let content = leadingBytes.starts(with: byteOrderMark) ? leadingBytes.dropFirst(byteOrderMark.count) : leadingBytes[...]
        return content.first { !whitespaceBytes.contains($0) } == UInt8(ascii: "{")
    }
}
