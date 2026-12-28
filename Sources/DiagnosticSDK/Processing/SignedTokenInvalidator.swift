import Foundation

enum SignedTokenInvalidator {
    static let invalidatedSignature = "InvalidatedByDiagnosticSDK"

    private static let signedTokenCandidatePrefix = "eyJ"

    private static let signedTokenRegularExpression = try? NSRegularExpression(
        pattern: #"(?:(?<![A-Za-z0-9_-])|(?<=%[0-9A-Fa-f]{2}))eyJ[A-Za-z0-9_-]*+\.[A-Za-z0-9_-]++\.[A-Za-z0-9_-]++(?!\.?[A-Za-z0-9_-])"#
    )

    static func invalidatingSignatures(in text: String) -> String {
        guard text.contains(signedTokenCandidatePrefix), let signedTokenRegularExpression else { return text }
        let matches = signedTokenRegularExpression.matches(in: text, range: NSRange(text.startIndex..<text.endIndex, in: text))
        var invalidatedText = text
        for match in matches.reversed() {
            guard let tokenRange = Range(match.range, in: invalidatedText),
                  let invalidatedToken = invalidatedToken(invalidatedText[tokenRange]) else { continue }
            invalidatedText.replaceSubrange(tokenRange, with: invalidatedToken)
        }
        return invalidatedText
    }

    private static func invalidatedToken(_ token: Substring) -> String? {
        let segments = token.split(separator: ".", omittingEmptySubsequences: false)
        guard segments.count == 3,
              segments[2] != invalidatedSignature,
              isSignedTokenHeader(segments[0]) else { return nil }
        return "\(segments[0]).\(segments[1]).\(invalidatedSignature)"
    }

    private static func isSignedTokenHeader(_ encodedHeader: Substring) -> Bool {
        guard let headerData = Data(base64URLEncoded: String(encodedHeader)),
              let header = try? JSONSerialization.jsonObject(with: headerData) as? [String: Any],
              let algorithm = header["alg"] as? String else { return false }
        return header["enc"] == nil && algorithm.lowercased() != "none"
    }
}
