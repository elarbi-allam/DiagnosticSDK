import SwiftUI
import Combine

struct ReplayGroupHeaderView: View {
    let group: ReplayInteractionGroup

    var body: some View {
        HStack(spacing: 8) {
            Text(group.path)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)

            Spacer(minLength: 12)

            if group.interactions.count > 1 {
                ReplayCountBadge(text: "×\(group.interactions.count)", tint: .orange)
                    .accessibilityLabel("\(group.interactions.count) recorded responses served in order")
            }
        }
        .textCase(nil)
    }
}

struct ReplayInteractionToggleRow: View {
    let interaction: ReplayInteractionItem
    let servedCount: Int
    let isEnabled: Bool
    let onToggle: (Bool) -> Void
    let onSelectDetails: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Button(action: onSelectDetails) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            ReplayHTTPMethodBadge(method: interaction.method)

                            Text(interaction.startedAt.formatted(date: .omitted, time: .standard))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()

                            if servedCount > 0 {
                                ReplayCountBadge(
                                    text: "Served ×\(servedCount)",
                                    systemImage: "checkmark.circle.fill",
                                    tint: .green
                                )
                                .accessibilityLabel("Served \(servedCount) times")
                            }
                        }

                        Text(interaction.hostAndPath)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)

                        if let query = interaction.queryDisplayLine {
                            ReplayRequestContentLine(systemImage: "questionmark.circle", content: query)
                        }

                        if let body = interaction.bodyDisplayLine {
                            ReplayRequestContentLine(systemImage: "curlybraces", content: body)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    ReplayDisclosureChevron()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(isEnabled ? 1 : 0.6)
            .accessibilityLabel("View request details")
            .accessibilityHint("Opens headers, body, and response for this request")

            Toggle("", isOn: Binding(
                get: { isEnabled },
                set: { onToggle($0) }
            ))
            .labelsHidden()
            .accessibilityLabel("Include request in replay")
        }
        .padding(.vertical, 6)
    }
}

struct ReplayUnmatchedRequestRow: View {
    let request: ReplayUnmatchedRequestItem
    let onSelectClosestRecordedRequest: () -> Void

    var body: some View {
        Button(action: onSelectClosestRecordedRequest) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        ReplayHTTPMethodBadge(method: request.method)

                        Text(request.lastOccurredAt.formatted(date: .omitted, time: .standard))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()

                        if request.occurrenceCount > 1 {
                            ReplayCountBadge(text: "×\(request.occurrenceCount)", tint: .orange)
                                .accessibilityLabel("Sent \(request.occurrenceCount) times")
                        }
                    }

                    Text(request.path)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Differs from the closest recorded request on")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        ForEach(request.differenceLabels, id: \.self) { differenceLabel in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Image(systemName: "notequal")
                                    .accessibilityHidden(true)
                                Text(differenceLabel)
                                    .multilineTextAlignment(.leading)
                            }
                            .font(.caption.weight(.semibold).monospaced())
                            .foregroundStyle(.orange)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if request.closestRecordedInteraction != nil {
                    ReplayDisclosureChevron()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(request.closestRecordedInteraction == nil)
        .padding(.vertical, 6)
        .accessibilityHint("Opens the closest recorded request")
    }
}

struct ReplayActivityCounter: View {
    let title: String
    let count: Int
    let systemImage: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                Text(title)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint)

            Text("\(count)")
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct ReplayRequestContentLine: View {
    let systemImage: String
    let content: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: systemImage)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)

            Text(content)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
        }
    }
}

private struct ReplayHTTPMethodBadge: View {
    let method: String

    private var accentColor: Color {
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

    var body: some View {
        Text(method)
            .font(.caption.weight(.bold))
            .foregroundStyle(accentColor)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

private struct ReplayCountBadge: View {
    let text: String
    var systemImage: String?
    let tint: Color

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
            }
            Text(text)
        }
        .font(.caption.weight(.bold))
        .foregroundStyle(tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(tint.opacity(0.16), in: Capsule())
    }
}

private struct ReplayDisclosureChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color.accentColor.opacity(0.85))
            .accessibilityHidden(true)
    }
}
