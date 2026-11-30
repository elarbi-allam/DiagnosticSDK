import SwiftUI

struct InteractionComparisonBar: View {
    @ObservedObject private var selection = InteractionComparisonSelection.shared

    var body: some View {
        if let selectedInteraction = selection.selectedInteraction {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: "Tap any request to compare it with")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        ReplayMethodBadge(method: selectedInteraction.interaction.request.method)
                        Text(verbatim: selectedInteraction.endpoint?.path ?? selectedInteraction.interaction.request.url)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Text(verbatim: selectedInteraction.caption)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { selection.clear() }
                } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Color(.tertiarySystemFill), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(verbatim: "Clear compare selection")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.1), radius: 10, x: 0, y: 3)
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
