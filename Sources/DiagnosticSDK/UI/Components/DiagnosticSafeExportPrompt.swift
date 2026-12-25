import SwiftUI
import UIKit

enum DiagnosticSafeExportPassword {
    private static let passphraseWordCount = 3
    private static let passphraseWords = [
        "acorn", "alpha", "amber", "apple", "arch", "atlas", "aura", "axis", "badge", "bamboo", "bark",
        "basil", "bay", "beach", "beam", "bear", "bell", "berry", "birch", "bird", "bison", "blaze", "bloom",
        "boat", "bolt", "bond", "brick", "brook", "bud", "cabin", "cake", "calm", "camel", "candy", "cape",
        "card", "cedar", "chalk", "chess", "cider", "cliff", "cloud", "clove", "coast", "cobra", "coin",
        "comet", "coral", "cove", "crane", "creek", "crest", "crow", "cube", "dawn", "deer", "delta", "desk",
        "dew", "disc", "dock", "dove", "drum", "dune", "eagle", "earth", "echo", "elm", "ember", "fable",
        "fern", "field", "fig", "finch", "fjord", "flame", "flint", "flute", "foam", "fog", "forge", "fox",
        "frost", "fruit", "gale", "gem", "ghost", "ginger", "glade", "glow", "goat", "gold", "grain",
        "grape", "grove", "gull", "harp", "hawk", "hazel", "heart", "heron", "hill", "honey", "horn", "ice",
        "iris", "ivory", "ivy", "jade", "jam", "jazz", "jet", "jewel", "judo", "kayak", "kelp", "kite",
        "kiwi", "koala", "lake", "lamp", "lark", "lava", "leaf", "lemon", "lilac", "lily", "lime", "linen",
        "lion", "llama", "lotus", "lunar", "lynx", "maple", "marsh", "mango", "melon", "mesa", "mint",
        "mist", "moon", "moose", "moss", "mule", "nest", "noble", "north", "oak", "oasis", "ocean", "olive",
        "onyx", "opal", "orbit", "otter", "owl", "palm", "panda", "pearl", "pecan", "pepper", "petal",
        "piano", "pine", "pixel", "plaza", "plum", "polar", "pond", "poppy", "prism", "pulse", "quail",
        "quartz", "quill", "rain", "raven", "reef", "ridge", "river", "robin", "rock", "rose", "ruby",
        "rune", "sage", "salt", "sand", "satin", "seal", "shell", "silk", "sky", "slate", "snow", "solar",
        "spark", "spice", "spring", "spruce", "star", "stone", "storm", "sugar", "sun", "swan", "tango",
        "tea", "tide", "tiger", "topaz", "torch", "tulip", "tuna", "vale", "vapor", "velvet", "violet",
        "vine", "wave", "wheat", "whale", "willow", "wind", "wolf", "wren", "yarn", "yeti", "zebra", "zinc",
        "zest", "ash", "bean", "canoe", "daisy", "hound", "mocha", "nectar", "pilot", "sable", "tower",
        "trail", "cocoa", "crisp", "dusk", "flora", "gecko", "haven", "igloo", "jolly", "karma", "lemur",
        "mural", "nova", "orca"
    ]

    enum ConfirmationState: Equatable {
        case awaitingConfirmation
        case mismatch
        case match
    }

    static func isAcceptable(password: String, confirmation: String) -> Bool {
        !password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && password == confirmation
    }

    static func confirmationState(password: String, confirmation: String) -> ConfirmationState {
        if confirmation.isEmpty { return .awaitingConfirmation }
        return isAcceptable(password: password, confirmation: confirmation) ? .match : .mismatch
    }

    static func promptMessage(password: String, confirmation: String, generatedPassphrase: String?) -> String {
        if isShowing(generatedPassphrase: generatedPassphrase, password: password, confirmation: confirmation) {
            return "Passphrase generated. Send it through another channel than the file."
        }
        switch confirmationState(password: password, confirmation: confirmation) {
        case .awaitingConfirmation:
            return "The session is encrypted with AES-256. Only someone with this password can open the file."
        case .mismatch:
            return "The passwords don't match."
        case .match:
            return "Passwords match. Send the password through another channel than the file."
        }
    }

    static func isShowing(generatedPassphrase: String?, password: String, confirmation: String) -> Bool {
        guard let generatedPassphrase else { return false }
        return password == generatedPassphrase && confirmation == generatedPassphrase
    }

    static func generatePassphrase() -> String {
        var randomNumberGenerator = SystemRandomNumberGenerator()
        let words = (0..<passphraseWordCount).compactMap { _ in passphraseWords.randomElement(using: &randomNumberGenerator) }
        let number = Int.random(in: 10...99, using: &randomNumberGenerator)
        return (words + ["\(number)"]).joined(separator: "-")
    }
}

struct DiagnosticSafeExportPrompt: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let onExport: (String) -> Void
    var onCancel: () -> Void = {}

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIViewController(context: Context) -> UIViewController {
        UIViewController()
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        let coordinator = context.coordinator

        guard isPresented else {
            if let activePopup = coordinator.activePopup, uiViewController.presentedViewController === activePopup {
                uiViewController.dismiss(animated: true)
            }
            coordinator.activePopup = nil
            return
        }
        guard coordinator.activePopup == nil else { return }

        let popup = UIHostingController(rootView: SafeExportPopup(
            onCancel: { [weak coordinator, weak uiViewController] in
                coordinator?.activePopup = nil
                uiViewController?.dismiss(animated: true) {
                    isPresented = false
                    onCancel()
                }
            },
            onExport: { [weak coordinator, weak uiViewController] password in
                coordinator?.activePopup = nil
                uiViewController?.dismiss(animated: true) {
                    isPresented = false
                    onExport(password)
                }
            }
        ))
        popup.modalPresentationStyle = .overFullScreen
        popup.modalTransitionStyle = .crossDissolve
        popup.view.backgroundColor = .clear
        coordinator.activePopup = popup

        DispatchQueue.main.async { [weak coordinator] in
            guard let coordinator else { return }
            guard isPresented, uiViewController.presentedViewController == nil else {
                coordinator.activePopup = nil
                return
            }
            uiViewController.present(popup, animated: true)
        }
    }

    final class Coordinator {
        var activePopup: UIViewController?
    }
}

private struct SafeExportPopup: View {
    let onCancel: () -> Void
    let onExport: (String) -> Void

    @State private var password = ""
    @State private var confirmation = ""
    @State private var isPasswordRevealed = false
    @State private var generatedPassphrase: String?
    @State private var isConfirmingCopy = false

    private var isShowingGeneratedPassphrase: Bool {
        DiagnosticSafeExportPassword.isShowing(generatedPassphrase: generatedPassphrase, password: password, confirmation: confirmation)
    }

    private var confirmationState: DiagnosticSafeExportPassword.ConfirmationState {
        DiagnosticSafeExportPassword.confirmationState(password: password, confirmation: confirmation)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .accessibilityHidden(true)

            VStack(spacing: 18) {
                header
                passwordFields
                passphraseActions
                actionButtons
            }
            .padding(20)
            .frame(maxWidth: 320)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 24, y: 8)
            .padding(.horizontal, 24)
        }
        .textInputAutocapitalization(.never)
        .disableAutocorrection(true)
    }

    private var header: some View {
        VStack(spacing: 6) {
            Image(systemName: "lock.doc.fill")
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text(verbatim: "Safe Export")
                .font(.headline)
            Text(verbatim: DiagnosticSafeExportPassword.promptMessage(
                password: password,
                confirmation: confirmation,
                generatedPassphrase: generatedPassphrase
            ))
            .font(.footnote)
            .foregroundStyle(confirmationState == .mismatch ? Color.red : Color.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .animation(.easeInOut(duration: 0.2), value: confirmationState)
        }
    }

    private var passwordFields: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                SafeExportPasswordField(title: "Password", text: $password, isRevealed: isPasswordRevealed)
                Button {
                    isPasswordRevealed.toggle()
                } label: {
                    Image(systemName: isPasswordRevealed ? "eye.slash" : "eye")
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(verbatim: isPasswordRevealed ? "Hide the password" : "Show the password")
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            Divider()
                .padding(.leading, 12)
            HStack(spacing: 8) {
                SafeExportPasswordField(title: "Confirm password", text: $confirmation, isRevealed: isPasswordRevealed)
                SafeExportConfirmationMark(state: confirmationState)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var passphraseActions: some View {
        HStack(spacing: 8) {
            SafeExportPillButton(title: "Generate", systemImage: "wand.and.stars", action: generatePassphrase)
                .accessibilityLabel(verbatim: "Generate a passphrase")
            if isShowingGeneratedPassphrase {
                SafeExportPillButton(
                    title: isConfirmingCopy ? "Copied" : "Copy",
                    systemImage: isConfirmingCopy ? "checkmark" : "doc.on.doc",
                    tint: isConfirmingCopy ? .green : .accentColor,
                    action: copyGeneratedPassphrase
                )
                .accessibilityLabel(verbatim: isConfirmingCopy ? "Copied" : "Copy the passphrase")
                .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isShowingGeneratedPassphrase)
    }

    private var actionButtons: some View {
        HStack(spacing: 10) {
            Button(action: onCancel) {
                Text(verbatim: "Cancel")
                    .font(.body.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Color(.tertiarySystemFill), in: Capsule())
            }
            .buttonStyle(.plain)

            Button {
                onExport(password)
            } label: {
                Text(verbatim: "Export")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Color.accentColor, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(!DiagnosticSafeExportPassword.isAcceptable(password: password, confirmation: confirmation))
            .opacity(DiagnosticSafeExportPassword.isAcceptable(password: password, confirmation: confirmation) ? 1 : 0.4)
        }
    }

    private func generatePassphrase() {
        let passphrase = DiagnosticSafeExportPassword.generatePassphrase()
        generatedPassphrase = passphrase
        password = passphrase
        confirmation = passphrase
        isPasswordRevealed = true
        isConfirmingCopy = false
    }

    private func copyGeneratedPassphrase() {
        guard let generatedPassphrase else { return }
        UIPasteboard.general.string = generatedPassphrase
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        isConfirmingCopy = true
        DispatchQueue.main.asyncAfter(deadline: .now() + DiagnosticCopyButton.confirmationDuration) {
            isConfirmingCopy = false
        }
    }
}

private struct SafeExportPasswordField: View {
    let title: String
    @Binding var text: String
    let isRevealed: Bool

    var body: some View {
        Group {
            if isRevealed {
                TextField(title, text: $text)
            } else {
                SecureField(title, text: $text)
            }
        }
        .textContentType(.newPassword)
    }
}

private struct SafeExportConfirmationMark: View {
    let state: DiagnosticSafeExportPassword.ConfirmationState

    var body: some View {
        switch state {
        case .awaitingConfirmation:
            EmptyView()
        case .mismatch:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.red)
                .accessibilityLabel(verbatim: "The passwords don't match")
        case .match:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .accessibilityLabel(verbatim: "Passwords match")
        }
    }
}

private struct SafeExportPillButton: View {
    let title: String
    let systemImage: String
    var tint: Color = .accentColor
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(tint.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
