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

struct ReplayPathAlignment: Identifiable, Equatable {
    let recordedEndpoint: ReplayEndpoint
    let basePath: String
    let route: String

    var id: ReplayEndpoint { recordedEndpoint }

    init?(recordedEndpoint: ReplayEndpoint, liveEndpoint: ReplayEndpoint) {
        guard recordedEndpoint.method == liveEndpoint.method, recordedEndpoint.path != liveEndpoint.path else { return nil }
        let recordedSegments = ReplayRecordedPath.segments(of: recordedEndpoint.path)
        let liveSegments = ReplayRecordedPath.segments(of: liveEndpoint.path)
        let sharedTrailingSegmentCount = zip(recordedSegments.reversed(), liveSegments.reversed())
            .prefix { $0 == $1 }
            .count
        guard sharedTrailingSegmentCount > 0, sharedTrailingSegmentCount < recordedSegments.count else { return nil }
        let baseSegmentCount = recordedSegments.count - sharedTrailingSegmentCount
        self.recordedEndpoint = recordedEndpoint
        self.basePath = "/" + recordedSegments[..<baseSegmentCount].joined(separator: "/")
        self.route = "/" + recordedSegments[baseSegmentCount...].joined(separator: "/")
    }
}
