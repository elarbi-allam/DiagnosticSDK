import Foundation

struct CapturedBody {
    let storedValue: String?
    let encoding: CapturedBodyEncoding?
    let sizeBytes: Int
    let captureLimitBytes: Int?
    let omission: CapturedBodyOmission?
    let kind: NetworkContentKind?

    init(
        data: Data?,
        receivedByteCount: Int? = nil,
        contentType: String?,
        maximumStoredByteCount: Int = DiagnosticConfiguration.current.captureLimits.maximumStoredBodyByteCount
    ) {
        let sizeBytes = max(receivedByteCount ?? 0, data?.count ?? 0)

        guard sizeBytes > 0 else {
            self.init(storedValue: nil, encoding: nil, sizeBytes: 0, omission: nil, kind: nil)
            return
        }

        let kind = NetworkContentType.kind(ofContentType: contentType, sniffing: data)
        guard kind.isCapturable else {
            self.init(storedValue: nil, encoding: nil, sizeBytes: sizeBytes, omission: .binaryContent, kind: kind)
            return
        }
        guard let data, !data.isEmpty else {
            self.init(storedValue: nil, encoding: nil, sizeBytes: sizeBytes, omission: .notObservableForTaskType, kind: kind)
            return
        }

        let isCompleteMultipart = kind == .multipart && sizeBytes == data.count
        let storedText = isCompleteMultipart
            ? StructuredBodyFormatter.multipartBodyWithoutBinaryContent(from: data, contentType: contentType)
            : nil
        let storedByteCount = storedText?.utf8.count ?? sizeBytes
        guard storedByteCount <= maximumStoredByteCount else {
            self.init(storedValue: nil, encoding: nil, sizeBytes: sizeBytes, captureLimitBytes: maximumStoredByteCount, omission: .sizeLimitExceeded, kind: kind)
            return
        }

        if let text = storedText ?? (kind.isTextual ? Self.decodeText(data, contentType: contentType) : nil) {
            self.init(storedValue: text, encoding: .text, sizeBytes: sizeBytes, omission: nil, kind: kind)
        } else {
            self.init(storedValue: data.base64EncodedString(), encoding: .base64, sizeBytes: sizeBytes, omission: nil, kind: kind)
        }
    }

    private init(
        storedValue: String?,
        encoding: CapturedBodyEncoding?,
        sizeBytes: Int,
        captureLimitBytes: Int? = nil,
        omission: CapturedBodyOmission?,
        kind: NetworkContentKind?
    ) {
        self.storedValue = storedValue
        self.encoding = encoding
        self.sizeBytes = sizeBytes
        self.captureLimitBytes = captureLimitBytes
        self.omission = omission
        self.kind = kind
    }

    static func data(fromStoredValue storedValue: String?, encoding: CapturedBodyEncoding?, contentType: String?) -> Data? {
        guard let storedValue, !storedValue.isEmpty else { return nil }
        switch encoding {
        case .text:
            let textEncoding = NetworkContentType.textEncoding(of: contentType) ?? .utf8
            return storedValue.data(using: textEncoding) ?? Data(storedValue.utf8)
        case .base64:
            return Data(base64Encoded: storedValue)
        case nil:
            return Data(base64Encoded: storedValue) ?? Data(storedValue.utf8)
        }
    }

    private static func decodeText(_ data: Data, contentType: String?) -> String? {
        String(data: data, encoding: NetworkContentType.textEncoding(of: contentType) ?? .utf8)
    }
}

extension RequestDetails {
    var bodyData: Data? {
        CapturedBody.data(
            fromStoredValue: bodyBase64,
            encoding: bodyEncoding ?? .text,
            contentType: NetworkContentType.contentTypeHeader(in: headers)
        )
    }
}

extension ResponseDetails {
    var bodyData: Data? {
        CapturedBody.data(
            fromStoredValue: bodyBase64,
            encoding: bodyEncoding,
            contentType: NetworkContentType.contentTypeHeader(in: headers)
        )
    }
}
