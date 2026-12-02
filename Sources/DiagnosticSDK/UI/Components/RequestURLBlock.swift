import SwiftUI

enum RequestURLPresentation: String, CaseIterable, Identifiable {
    case full = "Full"
    case parts = "Parts"

    var id: Self { self }
}

struct RequestURLBlock: View {
    let parts: RequestURLParts
    let onCopy: (String) -> Void

    @AppStorage("com.diagnosticsdk.requestURLPresentation") private var presentation = RequestURLPresentation.full

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(verbatim: "URL")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.secondary)
                Spacer()
                Picker(verbatim: "URL presentation", selection: $presentation) {
                    ForEach(RequestURLPresentation.allCases) { presentation in
                        Text(verbatim: presentation.rawValue).tag(presentation)
                    }
                }
                .pickerStyle(.segmented)
                .fixedSize()
                copyMenu
            }

            DiagnosticSelectableText(attributedText: presentedText)
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.secondary.opacity(0.22), lineWidth: 0.5)
            )
        }
    }

    private var presentedText: NSAttributedString {
        switch presentation {
        case .full: return DiagnosticAttributedTextBuilder.makeFullURLText(parts.fullURL)
        case .parts: return DiagnosticAttributedTextBuilder.makeURLPartsText(parts)
        }
    }

    private var copyMenu: some View {
        Menu {
            Button { onCopy(parts.fullURL) } label: {
                Label(verbatim: "Copy Full URL", systemImage: "link")
            }
            Button { onCopy(parts.baseURL) } label: {
                Label(verbatim: "Copy Base URL", systemImage: "server.rack")
            }
        } label: {
            DiagnosticCopyButtonLabel(isConfirmingCopy: false)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel(verbatim: "Copy URL")
    }
}
