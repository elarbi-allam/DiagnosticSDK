import Foundation

enum NetworkContentType {

    static func isJSON(_ contentType: String?) -> Bool {
        guard let normalizedContentType = contentType?.lowercased() else { return false }
        return normalizedContentType.contains("application/json") || normalizedContentType.contains("+json")
    }

    static func unsupportedBodyPlaceholder(forContentType contentType: String?) -> String {
        unsupportedBodyPlaceholderPrefix + (contentType ?? "unknown")
    }

    static func isUnsupportedBodyPlaceholder(_ body: String) -> Bool {
        body.hasPrefix(unsupportedBodyPlaceholderPrefix)
    }

    private static let unsupportedBodyPlaceholderPrefix = "can't save this type of content: "
}
