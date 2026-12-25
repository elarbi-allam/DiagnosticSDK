import SwiftUI
import UIKit

enum DiagnosticPasteboard {
    static func copyCapturedText(_ capturedText: String) {
        UIPasteboard.general.string = shareableText(of: capturedText)
    }

    static func shareableText(of capturedText: String) -> String {
        SessionTraceRedactor.sharing.invalidatingTokenSignatures(in: capturedText)
    }
}

struct DiagnosticCopyButtonLabel: View {
    let isConfirmingCopy: Bool

    var body: some View {
        labelContent
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(tint.opacity(0.12), in: Capsule())
    }

    private var labelContent: some View {
        HStack(spacing: 4) {
            Image(systemName: isConfirmingCopy ? "checkmark" : "doc.on.doc")
                .imageScale(.small)
            Text(verbatim: isConfirmingCopy ? "Copied" : "Copy")
        }
        .fixedSize()
        .foregroundColor(tint)
        .animation(.easeInOut(duration: 0.2), value: isConfirmingCopy)
    }

    private var tint: Color {
        isConfirmingCopy ? .green : .accentColor
    }
}

struct DiagnosticCopyButton: View {
    static let confirmationDuration: TimeInterval = 1.5

    let text: String

    @State private var isConfirmingCopy = false

    var body: some View {
        Button {
            DiagnosticPasteboard.copyCapturedText(text)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            isConfirmingCopy = true
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.confirmationDuration) {
                isConfirmingCopy = false
            }
        } label: {
            DiagnosticCopyButtonLabel(isConfirmingCopy: isConfirmingCopy)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel(verbatim: isConfirmingCopy ? "Copied" : "Copy")
    }
}

struct DiagnosticContentHeader: View {
    let title: String
    let copiedText: String?

    var body: some View {
        HStack(spacing: 8) {
            Text(verbatim: title)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.secondary)
            Spacer(minLength: 8)
            if let copiedText {
                DiagnosticCopyButton(text: copiedText)
            }
        }
    }
}
