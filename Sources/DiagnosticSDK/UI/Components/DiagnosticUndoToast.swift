import SwiftUI

struct DiagnosticUndoToast: View {
    static let undoWindowNanoseconds: UInt64 = 5_000_000_000

    let message: String
    let onUndo: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "trash")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.white.opacity(0.8))
            Text(message)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.white)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button(verbatim: "Undo", action: onUndo)
                .font(.subheadline.weight(.bold))
                .foregroundColor(.yellow)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.black.opacity(0.85), in: Capsule())
        .shadow(color: .black.opacity(0.2), radius: 8, x: 0, y: 3)
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: Text(verbatim: "Undo"), onUndo)
    }
}
