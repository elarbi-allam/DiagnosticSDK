import Foundation
import zlib

final class ZipFileWriter {
    enum Compression: UInt16 {
        case stored = 0
        case deflated = 8
    }

    private enum Signature {
        static let localFile: UInt32 = 0x0403_4B50
        static let centralDirectoryEntry: UInt32 = 0x0201_4B50
        static let endOfCentralDirectory: UInt32 = 0x0605_4B50
    }

    private static let versionNeeded: UInt16 = 20
    private static let utf8NamesFlag: UInt16 = 0x0800

    private let fileHandle: FileHandle
    private var offset = 0
    private var centralDirectory = Data()
    private var entryCount = 0

    init(creatingFileAt archiveURL: URL) throws {
        try Data().write(to: archiveURL)
        fileHandle = try FileHandle(forWritingTo: archiveURL)
    }

    func addFile(at fileURL: URL, path: String, compression: Compression) throws {
        try autoreleasepool {
            let content = try Data(contentsOf: fileURL, options: .mappedIfSafe)
            let modifiedAt = try fileURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? Date()
            try addFile(containing: content, modifiedAt: modifiedAt, path: path, compression: compression)
        }
    }

    func addFile(containing content: Data, modifiedAt: Date, path: String, compression: Compression) throws {
        try addEntry(path: path, content: content, modifiedAt: modifiedAt, compression: content.isEmpty ? .stored : compression)
    }

    func finish() throws {
        let centralDirectoryOffset = try Self.fieldValue(offset, as: UInt32.self)
        let entryCount = try Self.fieldValue(entryCount, as: UInt16.self)
        var ending = Data()
        ending.appendLittleEndian(Signature.endOfCentralDirectory)
        ending.appendLittleEndian(UInt16(0))
        ending.appendLittleEndian(UInt16(0))
        ending.appendLittleEndian(entryCount)
        ending.appendLittleEndian(entryCount)
        ending.appendLittleEndian(try Self.fieldValue(centralDirectory.count, as: UInt32.self))
        ending.appendLittleEndian(centralDirectoryOffset)
        ending.appendLittleEndian(UInt16(0))
        try write(centralDirectory)
        try write(ending)
        try fileHandle.close()
    }

    private func addEntry(path: String, content: Data, modifiedAt: Date, compression: Compression) throws {
        let storedContent = compression == .deflated ? try (content as NSData).compressed(using: .zlib) as Data : content
        let encodedPath = Data(path.utf8)
        let headerOffset = try Self.fieldValue(offset, as: UInt32.self)

        var description = Data()
        description.appendLittleEndian(Self.versionNeeded)
        description.appendLittleEndian(Self.utf8NamesFlag)
        description.appendLittleEndian(compression.rawValue)
        description.appendLittleEndian(Self.packedTime(of: modifiedAt))
        description.appendLittleEndian(Self.packedDate(of: modifiedAt))
        description.appendLittleEndian(Self.checksum(of: content))
        description.appendLittleEndian(try Self.fieldValue(storedContent.count, as: UInt32.self))
        description.appendLittleEndian(try Self.fieldValue(content.count, as: UInt32.self))
        description.appendLittleEndian(try Self.fieldValue(encodedPath.count, as: UInt16.self))
        description.appendLittleEndian(UInt16(0))

        var localHeader = Data()
        localHeader.appendLittleEndian(Signature.localFile)
        localHeader.append(description)
        localHeader.append(encodedPath)
        try write(localHeader)
        try write(storedContent)

        centralDirectory.appendLittleEndian(Signature.centralDirectoryEntry)
        centralDirectory.appendLittleEndian(Self.versionNeeded)
        centralDirectory.append(description)
        centralDirectory.append(Data(count: 10))
        centralDirectory.appendLittleEndian(headerOffset)
        centralDirectory.append(encodedPath)
        entryCount += 1
    }

    private func write(_ data: Data) throws {
        try fileHandle.write(contentsOf: data)
        offset += data.count
    }

    private static func checksum(of content: Data) -> UInt32 {
        content.withUnsafeBytes { bytes in
            UInt32(crc32_z(0, bytes.bindMemory(to: Bytef.self).baseAddress, bytes.count))
        }
    }

    private static func fieldValue<Field: FixedWidthInteger>(_ value: Int, as field: Field.Type) throws -> Field {
        guard let fieldValue = Field(exactly: value) else { throw CocoaError(.fileWriteUnknown) }
        return fieldValue
    }

    private static func packedTime(of date: Date) -> UInt16 {
        let calendar = Calendar(identifier: .gregorian)
        let hour = UInt16(calendar.component(.hour, from: date))
        let minute = UInt16(calendar.component(.minute, from: date))
        let second = UInt16(calendar.component(.second, from: date))
        return hour << 11 | minute << 5 | second / 2
    }

    private static func packedDate(of date: Date) -> UInt16 {
        let calendar = Calendar(identifier: .gregorian)
        let yearsSince1980 = UInt16(min(max(calendar.component(.year, from: date) - 1980, 0), 127))
        let month = UInt16(calendar.component(.month, from: date))
        let day = UInt16(calendar.component(.day, from: date))
        return yearsSince1980 << 9 | month << 5 | day
    }
}

private extension Data {
    mutating func appendLittleEndian<Field: FixedWidthInteger>(_ value: Field) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
