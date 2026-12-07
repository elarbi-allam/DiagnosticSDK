import SwiftUI
import UIKit

enum DiagnosticSafeExportPassword {
    private static let passphraseWords = [
        "amber", "anchor", "atlas", "bamboo", "beacon", "breeze", "canyon", "cedar",
        "comet", "coral", "cosmos", "delta", "ember", "falcon", "fjord", "forest",
        "galaxy", "glacier", "harbor", "horizon", "island", "jasmine", "jungle", "lagoon",
        "lantern", "maple", "meadow", "meteor", "nebula", "oasis", "orbit", "pebble",
        "pepper", "planet", "prairie", "quartz", "raven", "reef", "river", "saffron",
        "summit", "sunset", "tundra", "velvet", "violet", "walnut", "willow", "zephyr"
    ]

    static func isAcceptable(password: String, confirmation: String) -> Bool {
        !password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && password == confirmation
    }

    static func generatePassphrase() -> String {
        var randomNumberGenerator = SystemRandomNumberGenerator()
        let words = (0..<4).compactMap { _ in passphraseWords.randomElement(using: &randomNumberGenerator) }
        let number = Int.random(in: 10...99, using: &randomNumberGenerator)
        return (words + ["\(number)"]).joined(separator: "-")
    }
}

struct DiagnosticSafeExportSheet: View {
    let onExport: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirmation = ""
    @State private var generatedPassphrase: String?

    var body: some View {
        NavigationView {
            Form {
                Section {
                    SecureField(String("Password"), text: $password)
                    SecureField(String("Confirm password"), text: $confirmation)
                } footer: {
                    Text(verbatim: confirmationFooter)
                }

                Section {
                    Button(action: generatePassphrase) {
                        Label(verbatim: "Generate a passphrase", systemImage: "wand.and.stars")
                    }
                    if let generatedPassphrase {
                        HStack(spacing: 12) {
                            Text(verbatim: generatedPassphrase)
                                .font(.body.monospaced())
                                .textSelection(.enabled)
                            Spacer(minLength: 0)
                            Button {
                                UIPasteboard.general.string = generatedPassphrase
                            } label: {
                                Image(systemName: "doc.on.doc")
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(verbatim: "Copy the passphrase")
                        }
                    }
                } footer: {
                    Text(verbatim: "Send the password through another channel than the file.")
                }
            }
            .textInputAutocapitalization(.never)
            .disableAutocorrection(true)
            .navigationBarTitle(verbatim: "Safe Export", displayMode: .inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(verbatim: "Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: export) {
                        Text(verbatim: "Export").fontWeight(.semibold)
                    }
                    .disabled(!DiagnosticSafeExportPassword.isAcceptable(password: password, confirmation: confirmation))
                }
            }
        }
    }

    private var confirmationFooter: String {
        guard !confirmation.isEmpty, password != confirmation else {
            return "The file can only be opened with this password."
        }
        return "The passwords don't match."
    }

    private func generatePassphrase() {
        let passphrase = DiagnosticSafeExportPassword.generatePassphrase()
        generatedPassphrase = passphrase
        password = passphrase
        confirmation = passphrase
    }

    private func export() {
        onExport(password)
        dismiss()
    }
}
