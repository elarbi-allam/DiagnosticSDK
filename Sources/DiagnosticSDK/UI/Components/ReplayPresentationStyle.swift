import SwiftUI

extension ReplayLiveRequestSource {
    var symbolName: String {
        switch self {
        case .replayed: return "play.circle.fill"
        case .missed: return "exclamationmark.triangle.fill"
        case .resolved: return "arrow.clockwise.circle.fill"
        case .unavailableRecording: return "nosign"
        case .pathDiffers: return "signpost.right"
        case .network: return "globe"
        }
    }

    var tint: Color {
        switch self {
        case .replayed: return .purple
        case .missed: return .orange
        case .resolved: return .green
        case .pathDiffers: return .orange
        case .unavailableRecording, .network: return .secondary
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .replayed: return "Served from replay"
        case .missed: return "Served by the network, a recording almost matched"
        case .resolved: return "Served by the network, will be replayed on the next call"
        case .unavailableRecording: return "Not replayed, the recording of this request cannot be replayed"
        case .pathDiffers: return "Served by the network, a recording ends with the same path"
        case .network: return "Served by the network"
        }
    }

    var opensMismatchDetails: Bool {
        self == .missed || self == .resolved || self == .unavailableRecording || self == .pathDiffers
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
    var symbolName: String {
        switch self {
        case .everywhere: return "globe"
        case .endpoint: return "pin.fill"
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
        Image(systemName: source.symbolName)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(source.tint)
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
