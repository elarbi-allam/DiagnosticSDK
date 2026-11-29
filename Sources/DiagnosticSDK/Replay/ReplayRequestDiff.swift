import Foundation
import CryptoKit

enum ReplayDiffSide: CaseIterable {
    case live
    case recorded
}

enum ReplayDiffSection: CaseIterable, Identifiable {
    case url
    case query
    case headers
    case body

    var id: Self { self }
}

struct ReplaySectionDiff: Identifiable, Equatable {
    let section: ReplayDiffSection
    let rows: [TextDiffRow]
    let differenceStartRowIndices: [Int]

    var id: ReplayDiffSection { section }
    var differenceCount: Int { differenceStartRowIndices.count }
}

enum ReplayRequestDiffer {

    static func sectionDiffs(live liveRequest: RequestDetails, recorded recordedRequest: RequestDetails) -> [ReplaySectionDiff] {
        let liveLines = ReplayRequestDiffLines(request: liveRequest)
        let recordedLines = ReplayRequestDiffLines(request: recordedRequest)
        return ReplayDiffSection.allCases.map { section in
            let rows = TextLineDiff.alignedRows(old: recordedLines.lines(in: section), new: liveLines.lines(in: section))
            let differenceStartRowIndices = rows.indices.filter { rowIndex in
                rows[rowIndex].isDifference && (rowIndex == 0 || !rows[rowIndex - 1].isDifference)
            }
            return ReplaySectionDiff(section: section, rows: rows, differenceStartRowIndices: differenceStartRowIndices)
        }
    }
}

struct ReplayRequestDiffLines {
    private static let truncatedBodyLine = "[Body truncated]"
    private static let uncapturedBodyLine = "[Body not captured]"

    private let linesBySection: [ReplayDiffSection: [String]]

    init(request: RequestDetails) {
        let urlComponents = URL(string: request.url).flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
        linesBySection = [
            .url: Self.urlLines(method: request.method, urlComponents: urlComponents, rawURL: request.url),
            .query: Self.queryLines(of: urlComponents?.queryItems ?? []),
            .headers: Self.headerLines(of: request.headers ?? [:]),
            .body: Self.bodyLines(of: request)
        ]
    }

    func lines(in section: ReplayDiffSection) -> [String] {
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

    private static func bodyLines(of request: RequestDetails) -> [String] {
        guard request.bodyOmission == nil else { return [uncapturedBodyLine] }
        guard let bodyData = request.bodyData, !bodyData.isEmpty else {
            return request.bodySizeBytes > 0 ? [uncapturedBodyLine] : []
        }
        let bodyLines = normalizedBodyLines(of: bodyData, contentType: NetworkContentType.contentTypeHeader(in: request.headers))
        return request.isBodyTruncated == true ? bodyLines + [truncatedBodyLine] : bodyLines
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
