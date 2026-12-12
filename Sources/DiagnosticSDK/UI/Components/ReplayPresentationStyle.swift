import SwiftUI
import UIKit

extension Color {
    static let diagnosticWarningText = Color(UIColor { traitCollection in
        traitCollection.userInterfaceStyle == .dark
            ? .systemOrange
            : UIColor(red: 0.77, green: 0.33, blue: 0, alpha: 1)
    })
}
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

    var textTint: Color {
        self == .missed ? .diagnosticWarningText : tint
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
        case .missed: return "Almost replayed"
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

    var textTint: Color {
        self == .blocking ? .diagnosticWarningText : tint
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
        case .traceFileUnreadable:
            return "“\(traceTitle)” can't be read anymore. Swipe a session in History, then tap Replay."
        }
    }
}

extension ReplayRecordingAvailability {
    var title: String {
        switch self {
        case .replayable: return "Ready to replay"
        case .replayableNetworkFailure: return "Network failure, replayed as recorded"
        case .noResponse: return "No response was recorded"
        case .cancelledByApplication: return "Cancelled by the app while recording"
        case .responseBodyOverCaptureLimit(let bodySizeBytes, let captureLimitBytes):
            return CapturedBodyPresentation.sizeLimitDescription(bodySizeBytes: bodySizeBytes, captureLimitBytes: captureLimitBytes)
        case .responseBodyDroppedForMemoryBudget: return "Body removed to stay within the memory budget"
        case .responseBodyNotObservable: return "Body can't be observed for this kind of task"
        case .binaryResponseBodyNotCaptured(let isImage): return isImage ? "Image not captured" : "Binary response not captured"
        }
    }

    var guidance: String {
        switch self {
        case .replayable:
            return "The recorded response is served."
        case .replayableNetworkFailure:
            return "The recorded error is returned after the recorded duration."
        case .noResponse:
            return "Record this flow again to replay it."
        case .cancelledByApplication:
            return "Nothing was received, so this request uses the network."
        case .responseBodyOverCaptureLimit:
            return "Larger bodies are never stored, so this request uses the network."
        case .responseBodyDroppedForMemoryBudget:
            return "Save the session to History sooner to keep its bodies."
        case .responseBodyNotObservable:
            return "Download and stream tasks don't expose their body, so this request uses the network."
        case .binaryResponseBodyNotCaptured:
            return "Images and binary files are never stored, so this request uses the network."
        }
    }

    var symbolName: String {
        switch self {
        case .replayable: return "checkmark.circle"
        case .replayableNetworkFailure: return "exclamationmark.icloud"
        case .noResponse: return "wifi.slash"
        case .cancelledByApplication: return "xmark.circle"
        case .responseBodyOverCaptureLimit: return "externaldrive.badge.xmark"
        case .responseBodyDroppedForMemoryBudget: return "memorychip"
        case .responseBodyNotObservable: return "eye.slash"
        case .binaryResponseBodyNotCaptured(let isImage): return isImage ? "photo" : "doc.badge.ellipsis"
        }
    }

    private static func formattedByteCount(_ byteCount: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(byteCount), countStyle: .binary)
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

    var ignoredTitle: String {
        switch self {
        case .everywhere: return "Ignored everywhere"
        case .endpoint: return "Ignored on this endpoint"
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
    private static let width: CGFloat = 46

    let source: ReplayLiveRequestSource

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: source.symbolName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(source.tint)
            Text(verbatim: source.shortTitle)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(source.textTint)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: Self.width)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(source.accessibilityLabel)
    }
}

struct ReplayAlmostReplayedBanner: View {
    let count: Int
    let onFix: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: ReplayLiveRequestSource.missed.symbolName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ReplayLiveRequestSource.missed.tint)
            Text(verbatim: count == 1 ? "1 request almost replayed" : "\(count) requests almost replayed")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.diagnosticWarningText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 8)
            Button(action: onFix) {
                Text(verbatim: "Fix")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(ReplayLiveRequestSource.missed.tint, in: Capsule())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(verbatim: "Fix almost replayed requests")
            .accessibilityHint(verbatim: "Shows why each one was not replayed")
        }
        .frame(minHeight: 36)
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
