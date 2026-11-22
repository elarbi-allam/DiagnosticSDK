import Foundation

enum ReplayBaseURLError: Error, Equatable {
    case notAURL
    case otherServer
    case notAPrefixOfThePath
    case leavesNoRoute
}

struct ReplayBaseURL: Equatable {
    let serverURL: String
    let basePath: String

    var displayText: String { serverURL + basePath }

    init?(recordedURL: String, basePath: String = "") {
        guard let components = URLComponents(string: recordedURL), let serverURL = Self.serverURL(of: components) else { return nil }
        self.serverURL = serverURL
        self.basePath = basePath
    }

    static func basePath(fromTypedBaseURL typedText: String, recordedURL: String) -> Result<String, ReplayBaseURLError> {
        let trimmedText = typedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard
            let typedComponents = URLComponents(string: trimmedText),
            let typedServerURL = serverURL(of: typedComponents),
            let recordedComponents = URLComponents(string: recordedURL),
            let recordedServerURL = serverURL(of: recordedComponents)
        else {
            return .failure(.notAURL)
        }
        guard typedServerURL == recordedServerURL else { return .failure(.otherServer) }

        let typedPath = typedComponents.path.hasSuffix("/")
            ? String(typedComponents.path.dropLast())
            : typedComponents.path
        guard !typedPath.isEmpty else { return .success("") }

        let recordedPath = recordedComponents.path
        guard recordedPath.hasPrefix(typedPath + "/") else {
            return .failure(recordedPath == typedPath ? .leavesNoRoute : .notAPrefixOfThePath)
        }
        return .success(typedPath)
    }

    private static func serverURL(of components: URLComponents) -> String? {
        guard let scheme = components.scheme?.lowercased(), let host = components.host?.lowercased(), !host.isEmpty else { return nil }
        let port = components.port.map { ":\($0)" } ?? ""
        return "\(scheme)://\(host)\(port)"
    }
}
