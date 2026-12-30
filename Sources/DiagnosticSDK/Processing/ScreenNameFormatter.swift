import Foundation

enum ScreenNameFormatter {
    private static let technicalSuffixes = ["HostingController", "ViewController", "Controller", "Screen", "View"]
    private static let wordBoundaryPattern = "(?<=[\\p{Ll}\\p{N}])(?=\\p{Lu})|(?<=\\p{Lu})(?=\\p{Lu}\\p{Ll})|_+"

    static func readableName(of screenName: String) -> String {
        let suffix = technicalSuffixes.first { screenName.hasSuffix($0) && screenName.count > $0.count } ?? ""
        let readableName = screenName
            .dropLast(suffix.count)
            .replacingOccurrences(of: wordBoundaryPattern, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return readableName.isEmpty ? screenName : readableName
    }
}
