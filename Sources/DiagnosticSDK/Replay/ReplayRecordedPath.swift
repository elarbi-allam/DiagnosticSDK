import Foundation

struct ReplayRecordedPath: Equatable {
    let serverURL: String
    let segments: [String]
    let comparedSegmentStartIndex: Int

    init?(recordedURL: String, basePath: String = "") {
        guard
            let components = URLComponents(string: recordedURL),
            let scheme = components.scheme?.lowercased(),
            let host = components.host?.lowercased(),
            !host.isEmpty
        else { return nil }
        serverURL = "\(scheme)://\(host)\(components.port.map { ":\($0)" } ?? "")"
        segments = Self.segments(of: components.path)
        let baseSegmentCount = Self.segments(of: basePath).count
        comparedSegmentStartIndex = segments.starts(with: Self.segments(of: basePath)) && baseSegmentCount < segments.count
            ? baseSegmentCount
            : 0
    }

    var route: String {
        "/" + segments[comparedSegmentStartIndex...].joined(separator: "/")
    }

    var isComparedFromStart: Bool {
        comparedSegmentStartIndex == 0
    }

    var baseURL: String {
        serverURL + segments[..<comparedSegmentStartIndex].map { "/" + $0 }.joined()
    }

    var segmentAddableToBase: String? {
        comparedSegmentStartIndex < segments.count - 1 ? segments[comparedSegmentStartIndex] : nil
    }

    var segmentRemovableFromBase: String? {
        comparedSegmentStartIndex > 0 ? segments[comparedSegmentStartIndex - 1] : nil
    }

    func basePath(comparingFromSegmentAt segmentIndex: Int) -> String {
        guard segmentIndex > 0, segmentIndex < segments.count else { return "" }
        return "/" + segments[..<segmentIndex].joined(separator: "/")
    }

    static func segments(of path: String) -> [String] {
        path.split(separator: "/").map(String.init)
    }
}
