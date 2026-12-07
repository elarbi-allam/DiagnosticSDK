import Foundation

public struct CapturedNetworkError: Codable, Sendable, Equatable {
    public let domain: String
    public let code: Int

    public init(domain: String, code: Int) {
        self.domain = domain
        self.code = code
    }

    init?(capturing error: Error?) {
        guard let error else { return nil }
        let nsError = error as NSError
        self.init(domain: nsError.domain, code: nsError.code)
    }

    var isCancellation: Bool {
        domain == NSURLErrorDomain && code == URLError.cancelled.rawValue
    }

    func replayedError(localizedDescription: String?) -> NSError {
        NSError(
            domain: domain,
            code: code,
            userInfo: localizedDescription.map { [NSLocalizedDescriptionKey: $0] } ?? [:]
        )
    }
}
