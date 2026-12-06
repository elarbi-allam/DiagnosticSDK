import Foundation

enum CapturedBodyPresentation {

    private static let legacyUnsupportedContentPrefix = "can't save this type of content:"

    static func isLegacyUnsupportedContentPlaceholder(_ storedValue: String?, encoding: CapturedBodyEncoding?) -> Bool {
        encoding == nil && storedValue?.hasPrefix(legacyUnsupportedContentPrefix) == true
    }

    static let legacyUnsupportedContentBody = FormattedHTTPBody.notCaptured("Not captured by the SDK version that recorded this session.")

    static func formattedBody(
        data: Data?,
        contentType: String?,
        omission: CapturedBodyOmission?,
        sizeBytes: Int,
        captureLimitBytes: Int?
    ) -> FormattedHTTPBody {
        let formattedSize = formattedByteCount(sizeBytes)
        switch omission {
        case .binaryContent:
            return .notCaptured("Binary content not captured (\(contentType ?? "unknown type"), \(formattedSize)).")
        case .notObservableForTaskType:
            return .notCaptured("Body of \(formattedSize) not observable for this request type (downloaded to a file or streamed).")
        case .memoryBudget:
            return .notCaptured("Body of \(formattedSize) discarded to keep the session within its memory budget.")
        case .sizeLimitExceeded:
            return .notCaptured("\(sizeLimitDescription(bodySizeBytes: sizeBytes, captureLimitBytes: captureLimitBytes)), so it was not stored.")
        case nil:
            return HTTPPayloadFormatter.format(bodyData: data, contentType: contentType)
        }
    }

    static func sizeLimitDescription(bodySizeBytes: Int, captureLimitBytes: Int?) -> String {
        let bodySize = formattedByteCount(bodySizeBytes)
        guard let captureLimitBytes else { return "Body of \(bodySize) is over the capture limit" }
        return "Body of \(bodySize) is over the \(formattedByteCount(captureLimitBytes)) capture limit"
    }

    static func formattedByteCount(_ byteCount: Int) -> String {
        let kibibyte = 1_024
        let mebibyte = kibibyte * kibibyte
        switch byteCount {
        case ..<kibibyte:
            return byteCount == 1 ? "1 byte" : "\(byteCount) bytes"
        case ..<mebibyte:
            return String(format: "%.1f KB", locale: Locale(identifier: "en_US_POSIX"), Double(byteCount) / Double(kibibyte))
        default:
            return String(format: "%.1f MB", locale: Locale(identifier: "en_US_POSIX"), Double(byteCount) / Double(mebibyte))
        }
    }
}

extension RequestDetails {
    var contentType: String? {
        NetworkContentType.contentTypeHeader(in: headers)
    }

    var formattedBody: FormattedHTTPBody {
        formattedBody(of: bodyData)
    }

    func formattedBody(of bodyData: Data?) -> FormattedHTTPBody {
        guard !CapturedBodyPresentation.isLegacyUnsupportedContentPlaceholder(bodyBase64, encoding: bodyEncoding) else {
            return CapturedBodyPresentation.legacyUnsupportedContentBody
        }
        return CapturedBodyPresentation.formattedBody(
            data: bodyData,
            contentType: contentType,
            omission: bodyOmission,
            sizeBytes: bodySizeBytes,
            captureLimitBytes: bodyCaptureLimitBytes
        )
    }
}

extension ResponseDetails {
    var contentType: String? {
        NetworkContentType.contentTypeHeader(in: headers)
    }

    var formattedBody: FormattedHTTPBody {
        formattedBody(of: bodyData)
    }

    func formattedBody(of bodyData: Data?) -> FormattedHTTPBody {
        guard !CapturedBodyPresentation.isLegacyUnsupportedContentPlaceholder(bodyBase64, encoding: bodyEncoding) else {
            return CapturedBodyPresentation.legacyUnsupportedContentBody
        }
        return CapturedBodyPresentation.formattedBody(
            data: bodyData,
            contentType: contentType,
            omission: bodyOmission,
            sizeBytes: bodySizeBytes,
            captureLimitBytes: bodyCaptureLimitBytes
        )
    }
}
