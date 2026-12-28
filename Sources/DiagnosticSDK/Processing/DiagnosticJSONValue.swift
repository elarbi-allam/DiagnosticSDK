import Foundation

indirect enum DiagnosticJSONValue: Equatable {
    case object([DiagnosticJSONMember])
    case array([DiagnosticJSONValue])
    case string(String)
    case number(String)
    case bool(Bool)
    case null

    var childCount: Int? {
        switch self {
        case .object(let members): return members.count
        case .array(let elements): return elements.count
        case .string, .number, .bool, .null: return nil
        }
    }
}

struct DiagnosticJSONMember: Equatable {
    let key: String
    let value: DiagnosticJSONValue
}

struct DiagnosticJSONPath: Hashable {
    enum Component: Hashable {
        case key(String)
        case index(Int)
    }

    static let root = DiagnosticJSONPath(components: [])

    let components: [Component]

    func appending(_ component: Component) -> DiagnosticJSONPath {
        DiagnosticJSONPath(components: components + [component])
    }

    var displayText: String {
        guard !components.isEmpty else { return "root" }
        return components.enumerated().reduce(into: "") { text, enumeratedComponent in
            switch enumeratedComponent.element {
            case .key(let key) where Self.isPlainIdentifier(key):
                text += enumeratedComponent.offset == 0 ? key : ".\(key)"
            case .key(let key):
                text += "[\"\(key.replacingOccurrences(of: "\"", with: "\\\""))\"]"
            case .index(let index):
                text += "[\(index)]"
            }
        }
    }

    var replayFieldKey: String {
        guard !components.isEmpty else { return ReplayRequestDescription.wholeBodyFieldKey }
        return components.enumerated().reduce(into: "") { text, enumeratedComponent in
            switch enumeratedComponent.element {
            case .key(let key):
                text += enumeratedComponent.offset == 0 ? key : ".\(key)"
            case .index(let index):
                text += "[\(index)]"
            }
        }
    }

    private static func isPlainIdentifier(_ key: String) -> Bool {
        guard let firstCharacter = key.first, firstCharacter.isLetter || firstCharacter == "_" || firstCharacter == "$" else { return false }
        return key.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "$" }
    }
}

enum DiagnosticJSONParser {
    static let maximumNestingDepth = 128

    static func parse(_ data: Data) -> DiagnosticJSONValue? {
        data.withUnsafeBytes { rawBuffer in
            var scanner = DiagnosticJSONScanner(bytes: rawBuffer.bindMemory(to: UInt8.self))
            return scanner.parseDocument()
        }
    }
}

private struct DiagnosticJSONScanner {
    private static let byteOrderMark: [UInt8] = [0xEF, 0xBB, 0xBF]

    private let bytes: UnsafeBufferPointer<UInt8>
    private var position = 0

    init(bytes: UnsafeBufferPointer<UInt8>) {
        self.bytes = bytes
        if bytes.count >= 3, Array(bytes.prefix(3)) == Self.byteOrderMark {
            position = 3
        }
    }

    mutating func parseDocument() -> DiagnosticJSONValue? {
        guard let value = parseValue(depth: 0) else { return nil }
        skipWhitespace()
        return position == bytes.count ? value : nil
    }

    private mutating func parseValue(depth: Int) -> DiagnosticJSONValue? {
        guard depth < DiagnosticJSONParser.maximumNestingDepth else { return nil }
        skipWhitespace()
        guard let byte = currentByte else { return nil }
        switch byte {
        case UInt8(ascii: "{"): return parseObject(depth: depth)
        case UInt8(ascii: "["): return parseArray(depth: depth)
        case UInt8(ascii: "\""): return parseString().map(DiagnosticJSONValue.string)
        case UInt8(ascii: "t"): return consume("true") ? .bool(true) : nil
        case UInt8(ascii: "f"): return consume("false") ? .bool(false) : nil
        case UInt8(ascii: "n"): return consume("null") ? .null : nil
        default: return parseNumber().map(DiagnosticJSONValue.number)
        }
    }

    private mutating func parseObject(depth: Int) -> DiagnosticJSONValue? {
        position += 1
        var members: [DiagnosticJSONMember] = []
        skipWhitespace()
        if consumeByte(UInt8(ascii: "}")) { return .object(members) }
        repeat {
            skipWhitespace()
            guard currentByte == UInt8(ascii: "\""), let key = parseString() else { return nil }
            skipWhitespace()
            guard consumeByte(UInt8(ascii: ":")), let value = parseValue(depth: depth + 1) else { return nil }
            members.append(DiagnosticJSONMember(key: key, value: value))
            skipWhitespace()
        } while consumeByte(UInt8(ascii: ","))
        return consumeByte(UInt8(ascii: "}")) ? .object(members) : nil
    }

    private mutating func parseArray(depth: Int) -> DiagnosticJSONValue? {
        position += 1
        var elements: [DiagnosticJSONValue] = []
        skipWhitespace()
        if consumeByte(UInt8(ascii: "]")) { return .array(elements) }
        repeat {
            guard let element = parseValue(depth: depth + 1) else { return nil }
            elements.append(element)
            skipWhitespace()
        } while consumeByte(UInt8(ascii: ","))
        return consumeByte(UInt8(ascii: "]")) ? .array(elements) : nil
    }

    private mutating func parseString() -> String? {
        position += 1
        let contentStart = position
        while let byte = currentByte, byte != UInt8(ascii: "\""), byte != UInt8(ascii: "\\") {
            guard byte >= 0x20 else { return nil }
            position += 1
        }
        guard let terminator = currentByte else { return nil }
        if terminator == UInt8(ascii: "\"") {
            let text = String(decoding: UnsafeBufferPointer(rebasing: bytes[contentStart..<position]), as: UTF8.self)
            position += 1
            return text
        }
        var decodedBytes = Array(bytes[contentStart..<position])
        while let byte = currentByte {
            position += 1
            switch byte {
            case UInt8(ascii: "\""):
                return String(decoding: decodedBytes, as: UTF8.self)
            case UInt8(ascii: "\\"):
                guard appendEscapedCharacter(to: &decodedBytes) else { return nil }
            case ..<0x20:
                return nil
            default:
                decodedBytes.append(byte)
            }
        }
        return nil
    }

    private mutating func appendEscapedCharacter(to decodedBytes: inout [UInt8]) -> Bool {
        guard let escapeCode = currentByte else { return false }
        position += 1
        switch escapeCode {
        case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): decodedBytes.append(escapeCode)
        case UInt8(ascii: "b"): decodedBytes.append(0x08)
        case UInt8(ascii: "f"): decodedBytes.append(0x0C)
        case UInt8(ascii: "n"): decodedBytes.append(0x0A)
        case UInt8(ascii: "r"): decodedBytes.append(0x0D)
        case UInt8(ascii: "t"): decodedBytes.append(0x09)
        case UInt8(ascii: "u"):
            guard let scalar = parseUnicodeEscape() else { return false }
            decodedBytes.append(contentsOf: Array(String(Character(scalar)).utf8))
        default:
            return false
        }
        return true
    }

    private mutating func parseUnicodeEscape() -> Unicode.Scalar? {
        guard let leadingUnit = parseHexadecimalCodeUnit() else { return nil }
        guard (0xD800...0xDBFF).contains(leadingUnit) else {
            return Unicode.Scalar(leadingUnit) ?? Unicode.Scalar(0xFFFD)
        }
        guard consume("\\u"), let trailingUnit = parseHexadecimalCodeUnit(), (0xDC00...0xDFFF).contains(trailingUnit) else {
            return nil
        }
        return Unicode.Scalar(0x10000 + ((leadingUnit - 0xD800) << 10) + (trailingUnit - 0xDC00))
    }

    private mutating func parseHexadecimalCodeUnit() -> UInt32? {
        guard position + 4 <= bytes.count else { return nil }
        let hexadecimalText = String(decoding: UnsafeBufferPointer(rebasing: bytes[position..<position + 4]), as: UTF8.self)
        guard let codeUnit = UInt32(hexadecimalText, radix: 16) else { return nil }
        position += 4
        return codeUnit
    }

    private mutating func parseNumber() -> String? {
        let numberStart = position
        _ = consumeByte(UInt8(ascii: "-"))
        guard consumeDigits() else { return nil }
        if consumeByte(UInt8(ascii: ".")), !consumeDigits() { return nil }
        if consumeByte(UInt8(ascii: "e")) || consumeByte(UInt8(ascii: "E")) {
            _ = consumeByte(UInt8(ascii: "+")) || consumeByte(UInt8(ascii: "-"))
            guard consumeDigits() else { return nil }
        }
        return String(decoding: UnsafeBufferPointer(rebasing: bytes[numberStart..<position]), as: UTF8.self)
    }

    private mutating func consumeDigits() -> Bool {
        let digitsStart = position
        while let byte = currentByte, (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte) {
            position += 1
        }
        return position > digitsStart
    }

    private var currentByte: UInt8? {
        position < bytes.count ? bytes[position] : nil
    }

    private mutating func skipWhitespace() {
        while let byte = currentByte, byte == 0x20 || byte == 0x0A || byte == 0x0D || byte == 0x09 {
            position += 1
        }
    }

    private mutating func consumeByte(_ expectedByte: UInt8) -> Bool {
        guard currentByte == expectedByte else { return false }
        position += 1
        return true
    }

    private mutating func consume(_ keyword: String) -> Bool {
        let keywordBytes = Array(keyword.utf8)
        guard position + keywordBytes.count <= bytes.count,
              bytes[position..<position + keywordBytes.count].elementsEqual(keywordBytes) else { return false }
        position += keywordBytes.count
        return true
    }
}
