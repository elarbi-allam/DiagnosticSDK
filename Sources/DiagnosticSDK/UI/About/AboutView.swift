import SwiftUI

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    private let viewModel = AboutViewModel()

    var body: some View {
        NavigationView {
            Form {
                Section {
                    HStack {
                        Text(verbatim: "Installed version")
                        Spacer()
                        Text(viewModel.sdkVersion)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    .accessibilityElement(children: .combine)
                }

                Section {
                    linkRow("Documentation", systemImage: "book", url: SupportLinks.documentation)
                    linkRow("Changelog", systemImage: "list.bullet.rectangle", url: SupportLinks.changelog)
                }

                Section {
                    linkRow("Report a Bug", systemImage: "ladybug", url: viewModel.bugReportURL)
                } footer: {
                    Text(verbatim: "Opens a GitHub issue with the SDK version, iOS version and device filled in. Nothing about your app is included, and nothing is published until you submit it.")
                }
            }
            .navigationBarTitle(verbatim: "About DiagnosticSDK", displayMode: .inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Text(verbatim: "Done").bold()
                    }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
    }

    @ViewBuilder
    private func linkRow(_ title: String, systemImage: String, url: URL?) -> some View {
        if let url {
            Link(destination: url) {
                HStack {
                    Label(verbatim: title, systemImage: systemImage)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
        }
    }
}
