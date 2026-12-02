import Foundation

struct RequestURLParts: Equatable {
    struct QueryParameter: Equatable, Identifiable {
        let id: Int
        let name: String
        let value: String
    }

    let fullURL: String
    let baseURL: String
    let path: String
    let queryParameters: [QueryParameter]

    init?(urlString: String) {
        guard
            let components = URLComponents(string: urlString),
            let scheme = components.scheme,
            let host = components.host,
            !host.isEmpty
        else { return nil }
        fullURL = urlString
        baseURL = "\(scheme)://\(host)\(components.port.map { ":\($0)" } ?? "")"
        path = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
        queryParameters = (components.queryItems ?? []).enumerated().map { index, queryItem in
            QueryParameter(id: index, name: queryItem.name, value: queryItem.value ?? "")
        }
    }
}
