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
                    linkRow("Changelog", systemImage: "list.bullet.rectangle", url: viewModel.changelogURL)
                }

                Section {
                    ForEach(viewModel.websiteTools, content: WebsiteToolRow.init)
                    websiteAddressRow
                } header: {
                    Text(verbatim: "On the website")
                } footer: {
                    Text(verbatim: "Open this address on a computer. The website is made for a large screen, so a phone is not recommended.")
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

    private var websiteAddressRow: some View {
        HStack(spacing: 12) {
            Text(viewModel.websiteAddress)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 0)
            DiagnosticCopyButton(text: viewModel.websiteAddress)
        }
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

private struct WebsiteToolRow: View {
    let tool: WebsiteTool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: tool.symbolName)
                .font(.body.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(tool.title)
                    .font(.subheadline.weight(.semibold))
                Text(tool.explanation)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}
