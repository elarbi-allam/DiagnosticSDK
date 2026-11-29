import Foundation

enum DiagnosticTextSearch {
    static let maximumMatchCount = 1_000

    static func matchingRanges(of query: String, in text: String) -> [NSRange] {
        guard !query.isEmpty else { return [] }
        let searchedText = text as NSString
        var matchingRanges: [NSRange] = []
        var searchRange = NSRange(location: 0, length: searchedText.length)
        while matchingRanges.count < maximumMatchCount {
            let matchingRange = searchedText.range(of: query, options: .caseInsensitive, range: searchRange)
            guard matchingRange.location != NSNotFound else { break }
            matchingRanges.append(matchingRange)
            let nextLocation = matchingRange.location + matchingRange.length
            searchRange = NSRange(location: nextLocation, length: searchedText.length - nextLocation)
        }
        return matchingRanges
    }

    static func matchingPaths(of query: String, in root: DiagnosticJSONValue) -> [DiagnosticJSONPath] {
        guard !query.isEmpty else { return [] }
        var matchingPaths: [DiagnosticJSONPath] = []
        collectMatchingPaths(of: query, in: root, at: .root, into: &matchingPaths)
        return matchingPaths
    }

    static func ancestorPaths(of path: DiagnosticJSONPath) -> [DiagnosticJSONPath] {
        (0..<path.components.count).map { DiagnosticJSONPath(components: Array(path.components.prefix($0))) }
    }

    private static func collectMatchingPaths(
        of query: String,
        in value: DiagnosticJSONValue,
        at path: DiagnosticJSONPath,
        into matchingPaths: inout [DiagnosticJSONPath]
    ) {
        guard matchingPaths.count < maximumMatchCount else { return }
        if isMatching(query, path: path, value: value) {
            matchingPaths.append(path)
        }
        for child in DiagnosticJSONPrinter.childEntries(of: value, at: path) {
            collectMatchingPaths(of: query, in: child.value, at: child.path, into: &matchingPaths)
        }
    }

    private static func isMatching(_ query: String, path: DiagnosticJSONPath, value: DiagnosticJSONValue) -> Bool {
        if case .key(let key) = path.components.last, key.range(of: query, options: .caseInsensitive) != nil {
            return true
        }
        guard value.childCount == nil else { return false }
        return DiagnosticJSONPrinter.copyableText(of: value).range(of: query, options: .caseInsensitive) != nil
    }
}
