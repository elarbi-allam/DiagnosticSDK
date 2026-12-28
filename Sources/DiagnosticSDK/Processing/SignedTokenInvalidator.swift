import Foundation

enum SignedTokenInvalidator {
    static let invalidatedSignature = "InvalidatedByDiagnosticSDK"

    private static let encodedHeaderPrefix = "eyJ"
    private static let maximumEncodedHeaderLength = 16_384
    private static let maximumHeaderCandidateCount = 16

    private static let signedTokenRegularExpression = try? NSRegularExpression(
        pattern: #"eyJ[A-Za-z0-9_-]{12}[A-Za-z0-9_-]*(?:(?=(?:\.|%2[Ee])[A-Za-z0-9_-]+(?:\.|%2[Ee])([A-Za-z0-9_-]+))|)"#
    )

    static func invalidatingSignatures(in text: String) -> String {
        guard text.contains(encodedHeaderPrefix), let signedTokenRegularExpression else { return text }
        let invalidatedText = NSMutableString(string: text)
        let matches = signedTokenRegularExpression.matches(in: text, range: NSRange(location: 0, length: invalidatedText.length))
        for match in matches.reversed() {
            let signatureRange = match.range(at: 1)
            guard signatureRange.location != NSNotFound,
                  endsWithSignedTokenHeader(invalidatedText.substring(with: match.range)) else { continue }
            invalidatedText.replaceCharacters(in: signatureRange, with: invalidatedSignature)
        }
        return invalidatedText as String
    }

    private static func endsWithSignedTokenHeader(_ segment: String) -> Bool {
        let searchedSegment = segment.suffix(maximumEncodedHeaderLength)
        return searchedSegment.indices
            .lazy
            .map { searchedSegment[$0...] }
            .filter { $0.hasPrefix(encodedHeaderPrefix) }
            .prefix(maximumHeaderCandidateCount)
            .contains(where: isSignedTokenHeader)
    }

    private static func isSignedTokenHeader(_ encodedHeader: Substring) -> Bool {
        guard let headerData = Data(base64URLEncoded: String(encodedHeader)),
              let header = try? JSONSerialization.jsonObject(with: headerData) as? [String: Any],
              let algorithm = header["alg"] as? String else { return false }
        return header["enc"] == nil && algorithm.lowercased() != "none"
    }
}
