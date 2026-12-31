import SwiftUI

private enum SessionDetailsTab: String, CaseIterable, Identifiable {
    case session = "Session"
    case application = "App"
    case device = "Device"

    var id: Self { self }

    var roles: [SessionDetailsRole] {
        switch self {
        case .session: return [.session, .sdk]
        case .application: return [.application, .environment]
        case .device: return [.device]
        }
    }
}

struct SessionDetailsView: View {
    let snapshot: DiagnosticSessionSnapshot

    @State private var selectedTab = SessionDetailsTab.session
    @State private var isCopiedToastVisible = false

    var body: some View {
        let content = SessionDetailsContent(snapshot: snapshot)
        Form {
            ForEach(content.groups.filter { selectedTab.roles.contains($0.role) }) { group in
                Section(verbatim: group.role.rawValue) {
                    ForEach(group.rows, content: SessionDetailsRow.init)
                }
            }
        }
        .selectsAdjacentTabOnHorizontalSwipe($selectedTab, among: SessionDetailsTab.allCases)
        .safeAreaInset(edge: .top, spacing: 0) {
            tabPicker
        }
        .navigationBarTitle(verbatim: "Session Details", displayMode: .inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    copy(content.plainText)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .accessibilityLabel(verbatim: "Copy all session details")
            }
        }
        .overlay(alignment: .top) {
            if isCopiedToastVisible {
                CopiedToastView()
                    .padding(.top, 56)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.78), value: isCopiedToastVisible)
    }

    private var tabPicker: some View {
        Picker(verbatim: "Section", selection: $selectedTab) {
            ForEach(SessionDetailsTab.allCases) { tab in
                Text(tab.rawValue).tag(tab)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func copy(_ text: String) {
        DiagnosticPasteboard.copyCapturedText(text)
        isCopiedToastVisible = true
        DispatchQueue.main.asyncAfter(deadline: .now() + DiagnosticCopyButton.confirmationDuration) {
            isCopiedToastVisible = false
        }
    }
}

private struct SessionDetailsRow: View {
    @ScaledMetric(relativeTo: .subheadline) private var titleWidth: CGFloat = 104

    let row: SessionDetailsContent.Row

    var body: some View {
        Group {
            if row.isIdentifier {
                VStack(alignment: .leading, spacing: 4) {
                    title
                    value
                        .font(.callout.monospaced())
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    title
                        .frame(width: titleWidth, alignment: .leading)
                    value
                        .font(.callout.weight(.medium))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var title: some View {
        Text(row.title)
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }

    private var value: some View {
        Text(row.value)
            .foregroundColor(row.isMissing ? .secondary : .primary)
            .textSelection(.enabled)
    }
}
