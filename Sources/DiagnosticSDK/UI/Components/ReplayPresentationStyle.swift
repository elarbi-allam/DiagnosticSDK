import SwiftUI

extension ReplayLiveRequestSource {
    var symbolName: String {
        switch self {
        case .replayed: return "play.circle.fill"
        case .missed: return "exclamationmark.triangle.fill"
        case .resolved: return "checkmark.circle.fill"
        case .network: return "globe"
        }
    }

    var tint: Color {
        switch self {
        case .replayed: return .purple
        case .missed: return .orange
        case .resolved: return .green
        case .network: return .secondary
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .replayed: return "Served from replay"
        case .missed: return "Not replayed, a recording almost matched"
        case .resolved: return "Will be replayed next time"
        case .network: return "Served by the network"
        }
    }

    var opensMismatchDetails: Bool {
        self == .missed || self == .resolved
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
            Label("\(count)", systemImage: symbolName)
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
    func replayResizableSheetDetents() -> some View {
        if #available(iOS 16.0, *) {
            presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        } else {
            self
        }
    }
}
