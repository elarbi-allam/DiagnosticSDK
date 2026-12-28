import Foundation

enum NetworkTimingPhase: CaseIterable, Identifiable {
    case domainLookup
    case connection
    case secureConnection
    case requestSend
    case serverWait
    case download

    var id: Self { self }

    var title: String {
        switch self {
        case .domainLookup: return "DNS lookup"
        case .connection: return "Connection"
        case .secureConnection: return "TLS handshake"
        case .requestSend: return "Request sent"
        case .serverWait: return "Server wait"
        case .download: return "Download"
        }
    }

    var summary: String {
        switch self {
        case .domainLookup: return "Finding the server address."
        case .connection: return "Opening the connection to the server."
        case .secureConnection: return "Setting up encryption."
        case .requestSend: return "The request and its body leave the phone."
        case .serverWait: return "Your backend prepares the response (time to first byte)."
        case .download: return "The response arrives."
        }
    }

    var diagnosticHint: String {
        switch self {
        case .domainLookup: return "Long? Slow DNS, or the first call to this domain."
        case .connection: return "It disappears when a connection is reused."
        case .secureConnection: return "On every request? Connections are not being reused."
        case .requestSend: return "Long? Large upload or slow network."
        case .serverWait: return "Long? Look at the server."
        case .download: return "Long? Heavy response or slow network."
        }
    }

    var symbolName: String {
        switch self {
        case .domainLookup: return "magnifyingglass"
        case .connection: return "link"
        case .secureConnection: return "lock.fill"
        case .requestSend: return "arrow.up"
        case .serverWait: return "hourglass"
        case .download: return "arrow.down"
        }
    }

    var explanation: String {
        "\(summary) \(diagnosticHint)"
    }

    func milliseconds(in phases: NetworkTiming.Phases) -> Int? {
        switch self {
        case .domainLookup: return phases.domainLookupMs
        case .connection: return phases.connectionMs
        case .secureConnection: return phases.secureConnectionMs
        case .requestSend: return phases.requestSendMs
        case .serverWait: return phases.serverWaitMs
        case .download: return phases.downloadMs
        }
    }
}

struct NetworkTimingPhaseDuration: Identifiable, Equatable {
    let phase: NetworkTimingPhase
    let milliseconds: Int

    var id: NetworkTimingPhase { phase }
}

struct NetworkTimingBreakdown: Equatable {
    static let dominantPhaseMinimumShare = 0.4
    static let noticeableWaitingMinimumMilliseconds = 20
    private static let maximumMilliseconds = 1_000_000_000_000

    let isMeasuredByIOS: Bool
    let networkDurationMs: Int?
    let appPerceivedDurationMs: Int
    let phaseDurations: [NetworkTimingPhaseDuration]
    let connectionRows: [NetworkTimingRow]
    let observations: [String]

    init(timing: NetworkTiming) {
        isMeasuredByIOS = timing.source == .systemMetrics
        networkDurationMs = timing.networkDurationMs.map(Self.boundedDuration)
        appPerceivedDurationMs = Self.boundedDuration(timing.appPerceivedDurationMs)
        phaseDurations = timing.phases.map { phases in
            NetworkTimingPhase.allCases.compactMap { phase in
                phase.milliseconds(in: phases).map { NetworkTimingPhaseDuration(phase: phase, milliseconds: Self.boundedDuration($0)) }
            }
        } ?? []
        connectionRows = NetworkTimingRowsBuilder.makeConnectionRows(for: timing)
        observations = Self.observations(
            timing: timing,
            networkDurationMs: networkDurationMs,
            phaseDurations: phaseDurations,
            waitingDurationMs: Self.waitingDuration(networkDurationMs: networkDurationMs, appPerceivedDurationMs: appPerceivedDurationMs)
        )
    }

    private static func boundedDuration(_ milliseconds: Int) -> Int {
        min(max(milliseconds, 0), maximumMilliseconds)
    }

    var waitingDurationMs: Int? {
        Self.waitingDuration(networkDurationMs: networkDurationMs, appPerceivedDurationMs: appPerceivedDurationMs)
    }

    var scaleDurationMs: Int {
        max(appPerceivedDurationMs, networkDurationMs ?? 0, phaseDurations.reduce(0) { $0 + $1.milliseconds }, 1)
    }

    func share(ofMilliseconds milliseconds: Int) -> Double {
        Double(milliseconds) / Double(scaleDurationMs)
    }

    private static func waitingDuration(networkDurationMs: Int?, appPerceivedDurationMs: Int) -> Int? {
        guard let networkDurationMs, appPerceivedDurationMs > networkDurationMs else { return nil }
        return appPerceivedDurationMs - networkDurationMs
    }

    private static func observations(
        timing: NetworkTiming,
        networkDurationMs: Int?,
        phaseDurations:[NetworkTimingPhaseDuration],
        waitingDurationMs: Int?
    ) -> [String] {
        guard timing.source == .systemMetrics else {
            return ["iOS gave no measurements for this request, so only the duration felt by your app is shown."]
        }
        var observations: [String] = []
        if timing.isServedFromCache {
            observations.append("Served from the cache: the response did not come from the network.")
        }
        if let networkDurationMs, networkDurationMs > 0,
           let dominantPhase = phaseDurations.max(by: { $0.milliseconds < $1.milliseconds }),
           Double(dominantPhase.milliseconds) / Double(networkDurationMs) >= dominantPhaseMinimumShare {
            let percentage = Int((Double(dominantPhase.milliseconds) / Double(networkDurationMs) * 100).rounded())
            observations.append("\(dominantPhase.phase.title) takes \(percentage)% of the network time (\(dominantPhase.milliseconds) ms). \(dominantPhase.phase.explanation)")
        }
        if timing.isConnectionReused == false, phaseDurations.contains(where: { $0.phase == .secureConnection && $0.milliseconds > 0 }) {
            observations.append("A new secure connection was opened for this request. If this happens on every request, connections are not being reused.")
        }
        if let waitingDurationMs, waitingDurationMs >= noticeableWaitingMinimumMilliseconds {
            observations.append("Your app felt \(waitingDurationMs) ms more than the network: the request waited before leaving, or the response waited before reaching your code.")
        }
        return observations
    }
}

struct NetworkTimingGuideEntry: Identifiable {
    let title: String
    let symbolName: String
    let explanation: String

    var id: String { title }
}

enum NetworkTimingGuide {
    static let durations = [
        NetworkTimingGuideEntry(
            title: "Network, measured by iOS",
            symbolName: "antenna.radiowaves.left.and.right",
            explanation: "From the request leaving to the last byte of the response, split into the phases below."
        ),
        NetworkTimingGuideEntry(
            title: "Felt by your app",
            symbolName: "iphone",
            explanation: "From resume() to the moment your code receives the response. The striped part is the difference: the request waited before leaving, or the response waited before reaching your code, for example on a busy queue."
        )
    ]

    static let clockNote = "Clock: when iOS gives no measurements, only the duration felt by your app is shown."

    static let connectionFacts = [
        NetworkTimingGuideEntry(title: "Protocol", symbolName: "network", explanation: "The HTTP version used: http/1.1, h2 or h3."),
        NetworkTimingGuideEntry(title: "Reused connection", symbolName: "arrow.triangle.2.circlepath", explanation: "Yes when an open connection was used again, so DNS, connection and TLS were skipped."),
        NetworkTimingGuideEntry(title: "Served from cache", symbolName: "archivebox", explanation: "Yes when the response came from the URL cache instead of the network."),
        NetworkTimingGuideEntry(title: "Delivered by URLProtocol", symbolName: "arrow.uturn.left", explanation: "A URLProtocol answered instead of the network, for example Replay or another debugging tool."),
        NetworkTimingGuideEntry(title: "Redirects", symbolName: "arrow.turn.up.right", explanation: "How many redirects were followed before the final response."),
        NetworkTimingGuideEntry(title: "Bytes received", symbolName: "arrow.down.doc", explanation: "The size of the body as it travelled over the network, usually compressed by the server (gzip, br). iOS decompresses it before your app reads it, so this value is usually equal to or smaller than the size shown in Summary. Equal on a large JSON response? The server may not compress it. Zero or missing when the response came from the cache or a URLProtocol.")
    ]
}
