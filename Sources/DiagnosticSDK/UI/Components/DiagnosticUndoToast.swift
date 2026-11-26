import SwiftUI
import UIKit

struct DiagnosticUndoToast: View {
    static let undoWindowDuration: TimeInterval = 5
    static var undoWindowNanoseconds: UInt64 { UInt64(undoWindowDuration * 1_000_000_000) }

    private static let dismissDragDistance: CGFloat = 40

    let message: String
    let systemImage: String
    let onUndo: () -> Void
    let onCommit: () -> Void

    @State private var remainingFraction: CGFloat = 1
    @State private var dragOffset: CGFloat = 0

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .stroke(Color.secondary.opacity(0.2), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: remainingFraction)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: systemImage)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .frame(width: 28, height: 28)
            .accessibilityHidden(true)

            Text(verbatim: message)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)

            Spacer(minLength: 8)

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onUndo()
            } label: {
                Text(verbatim: "Undo")
                    .font(.subheadline.weight(.bold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())
            }
            .buttonStyle(.borderless)
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.12), radius: 12, x: 0, y: 4)
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
        .offset(y: dragOffset)
        .gesture(
            DragGesture()
                .onChanged { value in dragOffset = max(0, value.translation.height) }
                .onEnded { value in
                    if value.translation.height > Self.dismissDragDistance {
                        onCommit()
                    } else {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { dragOffset = 0 }
                    }
                }
        )
        .onAppear {
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            withAnimation(.linear(duration: Self.undoWindowDuration)) {
                remainingFraction = 0
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAction(named: Text(verbatim: "Undo"), onUndo)
    }
}
