import SwiftUI

struct DiagnosticExportProgressOverlay: View {
    var message = "Preparing the export…"
    var completedFraction: Double?
    var onCancel: (() -> Void)?

    var body: some View {
        ZStack {
            Color.black.opacity(0.18)
                .ignoresSafeArea()
            VStack(spacing: 12) {
                progressIndicator
                Text(verbatim: message)
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                if let onCancel {
                    Button(verbatim: "Cancel", role: .cancel, action: onCancel)
                        .font(.subheadline.weight(.semibold))
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .accessibilityElement(children: onCancel == nil ? .combine : .contain)
    }

    @ViewBuilder
    private var progressIndicator: some View {
        if let completedFraction {
            ProgressView(value: completedFraction)
                .frame(width: 200)
        } else {
            ProgressView()
        }
    }
}
