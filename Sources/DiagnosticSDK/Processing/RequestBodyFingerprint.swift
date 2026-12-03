import Foundation
import CryptoKit

enum RequestBodyFingerprint {

    static func isRecorded(for capturedBody: CapturedBody) -> Bool {
        capturedBody.isTruncated || capturedBody.omission == .binaryContent || capturedBody.kind == .multipart
    }

    static func make(of body: Data, contentType: String?) -> String {
        var hasher = SHA256()
        var unhashedStart = body.startIndex
        if let boundary = multipartBoundary(of: contentType) {
            while let boundaryRange = body.range(of: boundary, in: unhashedStart..<body.endIndex) {
                hasher.update(data: body[unhashedStart..<boundaryRange.lowerBound])
                unhashedStart = boundaryRange.upperBound
            }
        }
        hasher.update(data: body[unhashedStart..<body.endIndex])
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func multipartBoundary(of contentType: String?) -> Data? {
        guard NetworkContentType.kind(ofDeclaredContentType: contentType) == .multipart,
              let boundary = StructuredBodyFormatter.multipartBoundary(of: contentType) else { return nil }
        return Data(boundary.utf8)
    }
}

extension RequestDetails {
    var knownBodyFingerprint: String? {
        if let bodyFingerprint { return bodyFingerprint }
        guard bodyOmission == nil, isBodyTruncated != true, let bodyData, !bodyData.isEmpty else { return nil }
        return RequestBodyFingerprint.make(of: bodyData, contentType: NetworkContentType.contentTypeHeader(in: headers))
    }
}
