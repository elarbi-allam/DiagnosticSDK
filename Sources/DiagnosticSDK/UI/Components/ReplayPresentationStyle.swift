import SwiftUI
import UIKit

extension ReplayLiveRequestSource {
    var symbolName: String {
        switch self {
        case .replayed: return "play.circle.fill"
        case .missed: return "exclamationmark.triangle.fill"
        case .resolved: return "arrow.clockwise.circle.fill"
        case .unavailableRecording: return "nosign"
        case .network: return "globe"
        }
    }

    var tint: Color {
        switch self {
        case .replayed: return .purple
        case .missed: return .orange
        case .resolved: return .green
        case .unavailableRecording, .network: return .secondary
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .replayed: return "Served from replay"
        case .missed: return "Served by the network, a recording almost matched"
        case .resolved: return "Served by the network, will be replayed on the next call"
        case .unavailableRecording: return "Not replayed, the recording of this request cannot be replayed"
        case .network: return "Served by the network"
        }
    }

    var shortTitle: String {
        switch self {
        case .replayed: return "Replayed"
        case .missed: return "Near match"
        case .resolved: return "Ready"
        case .unavailableRecording: return "Can't replay"
        case .network: return "Network"
        }
    }

    var iconHelp: ReplayIconHelp {
        let explanation: String
        switch self {
        case .replayed: explanation = "Answered with the recorded response instead of the network."
        case .missed: explanation = "Went to the network because a recording almost matches. Tap the request to see what differs."
        case .resolved: explanation = "Went to the network, but a recording matches now. The next identical call is replayed."
        case .unavailableRecording: explanation = "A recording exists for this call but can't be replayed, for example because its response is missing."
        case .network: explanation = "No recording matches this call, so it went to the network."
        }
        return ReplayIconHelp(symbolName: symbolName, tint: tint, title: shortTitle, explanation: explanation)
    }

    var opensMismatchDetails: Bool {
        self == .missed || self == .resolved || self == .unavailableRecording
    }
}

enum ReplaySectionStatus: CaseIterable {
    case matching
    case blocking
    case notCompared
    case notComparable

    init(_ sectionComparison: ReplaySectionComparison) {
        if !sectionComparison.isCompared {
            self = .notCompared
        } else if !sectionComparison.isComparable {
            self = .notComparable
        } else {
            self = sectionComparison.isMatching ? .matching : .blocking
        }
    }

    var symbolName: String {
        switch self {
        case .matching: return "checkmark"
        case .blocking: return "xmark"
        case .notCompared: return "minus"
        case .notComparable: return "questionmark"
        }
    }

    var tint: Color {
        switch self {
        case .matching: return .green
        case .blocking: return .orange
        case .notCompared, .notComparable: return .gray
        }
    }

    var accessibilityDescription: String {
        switch self {
        case .matching: return "matches"
        case .blocking: return "differs"
        case .notCompared: return "not compared"
        case .notComparable: return "cannot be compared"
        }
    }

    var iconHelp: ReplayIconHelp {
        switch self {
        case .matching:
            return ReplayIconHelp(symbolName: symbolName, tint: tint, title: "Matches", explanation: "This part of the call is the same as in the recording.")
        case .blocking:
            return ReplayIconHelp(symbolName: symbolName, tint: tint, title: "Differs", explanation: "This part differs from the recording and blocks the replay until the field is ignored.")
        case .notCompared:
            return ReplayIconHelp(symbolName: symbolName, tint: tint, title: "Not compared", explanation: "This part is turned off in Match on, so it never blocks the replay.")
        case .notComparable:
            return ReplayIconHelp(symbolName: symbolName, tint: tint, title: "Can't be compared", explanation: "The content wasn't fully captured, so it never blocks the replay.")
        }
    }
}

enum ReplayRuleScopeChoice: CaseIterable {
    case thisEndpoint
    case everywhere

    var title: String {
        switch self {
        case .thisEndpoint: return "On This Endpoint"
        case .everywhere: return "Everywhere"
        }
    }

    var symbolName: String {
        switch self {
        case .thisEndpoint: return "pin.fill"
        case .everywhere: return "globe"
        }
    }
}

extension ReplayRestorationFailure {
    func explanation(traceTitle: String) -> String {
        switch self {
        case .passwordRequired:
            return "“\(traceTitle)” is encrypted. Swipe it in History and tap Replay to enter its password."
        case .traceFileDeleted:
            return "“\(traceTitle)” is no longer in History. Swipe a session in History, then tap Replay."
        }
    }
}

extension ReplayRecordingAvailability {
    var title: String {
        switch self {
        case .replayable: return "Ready to replay"
        case .noResponse: return "No response was recorded"
        case .missingResponseHeaders: return "Response headers are missing"
        case .incompleteResponseBody: return "Response body is incomplete"
        case .unsupportedResponseBody: return "Response body format is not supported"
        }
    }

    var symbolName: String {
        switch self {
        case .replayable: return "checkmark.circle"
        case .noResponse: return "wifi.slash"
        case .missingResponseHeaders: return "list.bullet.rectangle"
        case .incompleteResponseBody: return "scissors"
        case .unsupportedResponseBody: return "doc.badge.ellipsis"
        }
    }
}

extension ReplayMatchingSection: Identifiable {
    public var id: String { rawValue }

    var title: String {
        switch self {
        case .query: return "Query"
        case .headers: return "Headers"
        case .body: return "Body"
        }
    }

    var symbolName: String {
        switch self {
        case .query: return "link"
        case .headers: return "list.bullet.rectangle"
        case .body: return "curlybraces"
        }
    }

    var tint: Color {
        switch self {
        case .query: return .blue
        case .headers: return .teal
        case .body: return .indigo
        }
    }
}

extension ReplayRuleScope {
    static let legendIconHelps = [
        ReplayIconHelp(symbolName: "eye.slash", tint: .orange, title: "Ignore", explanation: "Stops comparing a field, so its value never blocks the replay."),
        ReplayIconHelp(symbolName: ReplayRuleScope.everywhere.symbolName, tint: .secondary, title: "Ignored everywhere", explanation: "The field is ignored on every endpoint."),
        ReplayIconHelp(symbolName: "pin.fill", tint: .orange, title: "Ignored on this endpoint", explanation: "The field is ignored only for this method and path.")
    ]

    var symbolName: String {
        switch self {
        case .everywhere: return "globe"
        case .endpoint: return "pin.fill"
        }
    }
}

extension ReplayDiffSection {
    var title: String {
        switch self {
        case .url: return "URL"
        case .query: return ReplayMatchingSection.query.title
        case .headers: return ReplayMatchingSection.headers.title
        case .body: return ReplayMatchingSection.body.title
        }
    }

    var symbolName: String {
        switch self {
        case .url: return "signpost.right"
        case .query: return ReplayMatchingSection.query.symbolName
        case .headers: return ReplayMatchingSection.headers.symbolName
        case .body: return ReplayMatchingSection.body.symbolName
        }
    }

    var emptyTitle: String {
        switch self {
        case .url: return "No URL"
        case .query: return "No query parameters"
        case .headers: return "No headers"
        case .body: return "No body"
        }
    }
}

extension ReplaySectionDiff {
    var accessibilityLabel: String {
        switch differenceCount {
        case 0: return "\(section.title), identical"
        case 1: return "\(section.title), 1 difference"
        default: return "\(section.title), \(differenceCount) differences"
        }
    }
}

extension ReplayDiffSide {
    var title: String {
        switch self {
        case .live: return "Live request"
        case .recorded: return "Recording"
        }
    }

    var symbolName: String {
        switch self {
        case .live: return "iphone"
        case .recorded: return "archivebox"
        }
    }

    var changeMarker: String {
        switch self {
        case .live: return "+"
        case .recorded: return "−"
        }
    }

    var changeColor: UIColor {
        switch self {
        case .live: return .systemGreen
        case .recorded: return .systemRed
        }
    }

    var iconHelp: ReplayIconHelp {
        switch self {
        case .live:
            return ReplayIconHelp(
                symbolName: symbolName,
                tint: Color(changeColor),
                title: title,
                explanation: "Top pane. Green lines exist only in the call sent by the app; dark green marks the exact characters that changed."
            )
        case .recorded:
            return ReplayIconHelp(
                symbolName: symbolName,
                tint: Color(changeColor),
                title: title,
                explanation: "Bottom pane. Red lines exist only in the recording; dark red marks the exact characters that changed."
            )
        }
    }
}

extension ReplayFieldRuleState {
    var symbolName: String {
        switch self {
        case .compared: return "eye.circle"
        case .ignoredEverywhere: return ReplayRuleScope.everywhere.symbolName
        case .ignoredAtEndpoint: return "pin.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .compared: return .green
        case .ignoredEverywhere: return .secondary
        case .ignoredAtEndpoint: return .orange
        }
    }

    var legendTitle: String {
        switch self {
        case .compared: return "Compared"
        case .ignoredEverywhere: return "Everywhere"
        case .ignoredAtEndpoint: return "Here"
        }
    }
}

enum ReplayRecordGroupStyle {
    private static let groupTints: [Color] = [.blue, .teal, .indigo, .pink, .orange, .mint]
    private static let backgroundOpacity = 0.07

    static func background(forGroupIndex groupIndex: Int) -> some View {
        Color(.secondarySystemGroupedBackground)
            .overlay(groupTints[groupIndex % groupTints.count].opacity(backgroundOpacity))
    }
}

enum ReplayHTTPMethodStyle {
    static func accentColor(for method: String) -> Color {
        switch method.uppercased() {
        case "GET": return .blue
        case "POST": return .green
        case "PUT": return .orange
        case "PATCH": return .purple
        case "DELETE": return .red
        case "HEAD", "OPTIONS", "CONNECT", "TRACE": return .gray
        default: return .indigo
        }
    }
}

struct ReplayMethodBadge: View {
    let method: String

    var body: some View {
        let accentColor = ReplayHTTPMethodStyle.accentColor(for: method)
        Text(method.uppercased())
            .font(.caption2.weight(.bold))
            .foregroundStyle(accentColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

struct ReplayEndpointHeader: View {
    let endpoint: ReplayEndpoint

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            ReplayMethodBadge(method: endpoint.method)
            Text(endpoint.path)
                .font(.subheadline.weight(.semibold))
                .lineLimit(3)
                .truncationMode(.middle)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct ReplayIgnoreCapsule: View {
    let symbolName: String

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbolName)
            Text(verbatim: "Ignore")
        }
        .font(.caption.weight(.bold))
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color.orange, in: Capsule())
        .fixedSize()
    }
}

struct ReplaySourceBadge: View {
    let source: ReplayLiveRequestSource

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: source.symbolName)
                .font(.subheadline.weight(.semibold))
            Text(verbatim: source.shortTitle)
                .font(.system(size: 9, weight: .bold))
                .lineLimit(1)
        }
        .foregroundStyle(source.tint)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(source.accessibilityLabel)
    }
}

struct ReplayCounterChip: View {
    let symbolName: String
    let count: Int
    let tint: Color
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(verbatim: "\(count)", systemImage: symbolName)
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(isSelected ? Color.white : tint)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(isSelected ? tint : tint.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isSelected)
    }
}

extension View {
    @ViewBuilder
    func replayResizableSheetDetents(opensExpanded: Bool = false) -> some View {
        if #available(iOS 16.0, *) {
            modifier(ReplayResizableSheetDetents(opensExpanded: opensExpanded))
        } else {
            self
        }
    }
}

@available(iOS 16.0, *)
private struct ReplayResizableSheetDetents: ViewModifier {
    @State private var selectedDetent: PresentationDetent

    init(opensExpanded: Bool) {
        _selectedDetent = State(initialValue: opensExpanded ? .large : .medium)
    }

    func body(content: Content) -> some View {
        content
            .presentationDetents([.medium, .large], selection: $selectedDetent)
            .presentationDragIndicator(.visible)
    }
}
