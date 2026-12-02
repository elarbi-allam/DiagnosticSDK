import Foundation

enum ComparedInteractionOrigin: Equatable {
    case live
    case history(sessionTitle: String)
    case recording(traceTitle: String?)

    var title: String {
        switch self {
        case .live: return "Live"
        case .history(let sessionTitle): return "History · \(sessionTitle)"
        case .recording(let traceTitle): return traceTitle.map { "Recording · \($0)" } ?? "Recording"
        }
    }

    @MainActor
    static func activeReplayRecording(replayManager: ReplayManager = .shared) -> ComparedInteractionOrigin {
        .recording(traceTitle: ReplayManager.traceTitle(ofTraceFileID: replayManager.activeReplayTraceFileId))
    }

    func comparedInteractionID(ofInteractionID interactionID: String) -> String {
        "\(title)|\(interactionID)"
    }
}

struct ComparedInteraction: Identifiable {
    let interaction: NetworkInteraction
    let origin: ComparedInteractionOrigin

    var id: String { origin.comparedInteractionID(ofInteractionID: interaction.id) }

    var endpoint: ReplayEndpoint? {
        ReplayEndpoint(recordedRequest: interaction.request)
    }

    var caption: String {
        "\(origin.title) · \(interaction.startedAt.formatted(date: .omitted, time: .standard))"
    }
}

struct InteractionComparison: Identifiable {
    let top: ComparedInteraction
    let bottom: ComparedInteraction

    var id: String { "\(top.id)|\(bottom.id)" }

    var swapped: InteractionComparison {
        InteractionComparison(top: bottom, bottom: top)
    }
}
