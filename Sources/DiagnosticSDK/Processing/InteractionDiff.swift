import Foundation
import CryptoKit

enum InteractionDiffPart: CaseIterable, Identifiable {
    case request
    case response

    var id: Self { self }
}

enum InteractionDiffSection: CaseIterable, Identifiable {
    case url
    case query
    case requestHeaders
    case requestBody
    case status
    case responseHeaders
    case responseBody

    var id: Self { self }

    var part: InteractionDiffPart {
        switch self {
        case .url, .query, .requestHeaders, .requestBody: return .request
        case .status, .responseHeaders, .responseBody: return .response
        }
    }
}

struct InteractionSectionDiff: Identifiable, Equatable {
    let section: InteractionDiffSection
    let rows: [TextDiffRow]
    let differenceStartRowIndices: [Int]

    var id: InteractionDiffSection { section }
    var differenceCount: Int { differenceStartRowIndices.count }
}

enum InteractionDiffer {

    static func sectionDiffs(top topInteraction: NetworkInteraction, bottom bottomInteraction: NetworkInteraction) -> [InteractionSectionDiff] {
        let topLines = InteractionDiffLines(interaction: topInteraction)
        let bottomLines = InteractionDiffLines(interaction: bottomInteraction)
        return InteractionDiffSection.allCases.map { section in
            let rows = TextLineDiff.alignedRows(old: bottomLines.lines(in: section), new: topLines.lines(in: section))
            let differenceStartRowIndices = rows.indices.filter { rowIndex in
                rows[rowIndex].isDifference && (rowIndex == 0 || !rows[rowIndex - 1].isDifference)
            }
            return InteractionSectionDiff(section: section, rows: rows, differenceStartRowIndices: differenceStartRowIndices)
        }
    }
}

struct InteractionDiffLines {
    private static let truncatedBodyLine = "[Body truncated]"
    private static let uncapturedBodyLine = "[Body not captured]"
    private static let missingResponseLine = "[No response]"

    private let linesBySection: [InteractionDiffSection: [String]]

    init(interaction: NetworkInteraction) {
        let request = interaction.request
        let urlComponents = URL(string: request.url).flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
        var linesBySection: [InteractionDiffSection: [String]] = [
            .url: Self.urlLines(method: request.method, urlComponents: urlComponents, rawURL: request.url),
            .query: Self.queryLines(of: urlComponents?.queryItems ?? []),
            .requestHeaders: Self.headerLines(of: request.headers ?? [:]),
            .requestBody: Self.bodyLines(
                of: request.bodyData,
                contentType: NetworkContentType.contentTypeHeader(in: request.headers),
                declaredByteCount: request.bodySizeBytes,
                isTruncated: request.isBodyTruncated == true,
                isOmitted: request.bodyOmission != nil
            )
        ]
        if let response = interaction.response {
            linesBySection[.status] = Self.statusLines(of: response)
            linesBySection[.responseHeaders] = Self.headerLines(of: response.headers ?? [:])
            linesBySection[.responseBody] = Self.bodyLines(
                of: response.bodyData,
                contentType: NetworkContentType.contentTypeHeader(in: response.headers),
                declaredByteCount: response.bodySizeBytes,
                isTruncated: response.isBodyTruncated == true,
                isOmitted: response.bodyOmission != nil
            )
        } else {
            linesBySection[.status] = [Self.missingResponseLine]
        }
        self.linesBySection = linesBySection
    }

    func lines(in section: InteractionDiffSection) -> [String] {
        linesBySection[section] ?? []
    }

    private static func urlLines(method: String, urlComponents: URLComponents?, rawURL: String) -> [String] {
        guard let urlComponents, let host = urlComponents.host else { return ["method: \(method.uppercased())", "url: \(rawURL)"] }
        let origin = "\(urlComponents.scheme ?? "")://\(host)" + (urlComponents.port.map { ":\($0)" } ?? "")
        return [
            "method: \(method.uppercased())",
            "host: \(origin)",
            "path: \(urlComponents.path.isEmpty ? "/" : urlComponents.path)"
        ]
    }

    private static func queryLines(of queryItems: [URLQueryItem]) -> [String] {
        queryItems
            .map { queryItem in queryItem.value.map { "\(queryItem.name) = \($0)" } ?? queryItem.name }
            .sorted()
    }

    private static func headerLines(of headers: [String: String]) -> [String] {
        headers
            .map { "\($0.key.lowercased()): \($0.value)" }
            .sorted()
    }

    private static func statusLines(of response: ResponseDetails) -> [String] {
        let statusLine = "status: \(SessionReportStatus(response: response).label)"
        return [statusLine] + (response.errorDescription.map { ["error: \($0)"] } ?? [])
    }

    private static func bodyLines(
        of bodyData: Data?,
        contentType: String?,
        declaredByteCount: Int,
        isTruncated: Bool,
        isOmitted: Bool
    ) -> [String] {
        guard !isOmitted else { return [uncapturedBodyLine] }
        guard let bodyData, !bodyData.isEmpty else {
            return declaredByteCount > 0 ? [uncapturedBodyLine] : []
        }
        let bodyLines = normalizedBodyLines(of: bodyData, contentType: contentType)
        return isTruncated ? bodyLines + [truncatedBodyLine] : bodyLines
    }

    private static func normalizedBodyLines(of bodyData: Data, contentType: String?) -> [String] {
        let contentKind = NetworkContentType.kind(ofContentType: contentType, sniffing: bodyData)
        switch contentKind {
        case .image, .binary:
            return binarySummaryLines(of: bodyData, contentType: contentType)
        case .multipart:
            return StructuredBodyFormatter.multipartSummary(from: bodyData, contentType: contentType).map(splitIntoLines)
                ?? binarySummaryLines(of: bodyData, contentType: contentType)
        case .xml, .html:
            if let indentedXML = StructuredBodyFormatter.indentedXML(from: bodyData) {
                return splitIntoLines(indentedXML)
            }
        case .json, .jsonLines, .formURLEncoded, .plainText:
            break
        }

        let textEncoding = NetworkContentType.textEncoding(of: contentType) ?? .utf8
        guard let text = String(data: bodyData, encoding: textEncoding) ?? String(data: bodyData, encoding: .utf8) else {
            return binarySummaryLines(of: bodyData, contentType: contentType)
        }
        switch contentKind {
        case .json:
            return jsonLines(of: bodyData) ?? splitIntoLines(text)
        case .jsonLines:
            return StructuredBodyFormatter.jsonLinesArray(from: text).map(splitIntoLines) ?? splitIntoLines(text)
        case .formURLEncoded:
            return StructuredBodyFormatter.formFields(from: text).map { splitIntoLines($0).sorted() } ?? splitIntoLines(text)
        case .xml, .html, .plainText, .multipart, .image, .binary:
            return splitIntoLines(text)
        }
    }

    private static func jsonLines(of bodyData: Data) -> [String]? {
        guard let jsonObject = try? JSONSerialization.jsonObject(with: bodyData, options: [.fragmentsAllowed]) else { return nil }
        guard var jsonDictionary = jsonObject as? [String: Any], let graphQLQuery = jsonDictionary.removeValue(forKey: "query") as? String else {
            return DiagnosticJSONFormatting.prettyString(fromJSONObject: jsonObject).map(splitIntoLines)
        }
        let queryLines = ["query:"] + splitIntoLines(graphQLQuery).map { "  " + $0 }
        let remainingLines = jsonDictionary.isEmpty ? [] : DiagnosticJSONFormatting.prettyString(fromJSONObject: jsonDictionary).map(splitIntoLines) ?? []
        return queryLines + remainingLines
    }

    private static func binarySummaryLines(of bodyData: Data, contentType: String?) -> [String] {
        let fingerprint = SHA256.hash(data: bodyData).map { String(format: "%02x", $0) }.joined()
        return [
            "[Binary content]",
            "type: \(contentType ?? "unknown")",
            "size: \(CapturedBodyPresentation.formattedByteCount(bodyData.count))",
            "sha-256: \(fingerprint)"
        ]
    }

    private static func splitIntoLines(_ text: String) -> [String] {
        text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
    }
}
