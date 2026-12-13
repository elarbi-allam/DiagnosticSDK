import SwiftUI

struct ReplayIconHelp: Identifiable {
    let symbolName: String
    let tint: Color
    let title: String
    let explanation: String

    var id: String { "\(symbolName)|\(title)" }
}

private struct ReplayIconLegendPresenterKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    var replayIconLegendPresenter: (() -> Void)? {
        get { self[ReplayIconLegendPresenterKey.self] }
        set { self[ReplayIconLegendPresenterKey.self] = newValue }
    }
}

extension View {
    func replayIconLegendHost() -> some View {
        modifier(ReplayIconLegendHostModifier())
    }
}

private struct ReplayIconLegendHostModifier: ViewModifier {
    @State private var isLegendPresented = false

    func body(content: Content) -> some View {
        content
            .environment(\.replayIconLegendPresenter) { isLegendPresented = true }
            .sheet(isPresented: $isLegendPresented) {
                ReplayIconLegendView()
            }
    }
}

struct ReplayIconHelpRow: View {
    let iconHelp: ReplayIconHelp

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: iconHelp.symbolName)
                .font(.title3.weight(.semibold))
                .foregroundStyle(iconHelp.tint)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 4) {
                Text(iconHelp.title)
                    .font(.subheadline.weight(.semibold))
                Text(iconHelp.explanation)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct ReplayIconLegendButton: View {
    @Environment(\.replayIconLegendPresenter) private var presentLegend

    var body: some View {
        if let presentLegend {
            Button(action: presentLegend) {
                Image(systemName: "questionmark.circle")
            }
            .accessibilityLabel(verbatim: "Icon legend")
        }
    }
}

struct ReplayIconLegendLink: View {
    @Environment(\.replayIconLegendPresenter) private var presentLegend

    var body: some View {
        if let presentLegend {
            Button(action: presentLegend) {
                Text(verbatim: "What do the icons mean?")
                    .font(.subheadline)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

struct ReplayIconLegendView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                legendSection(title: "Requests", iconHelps: ReplayLiveRequestSource.allCases.map(\.iconHelp))
                legendSection(title: "Recordings", iconHelps: ReplayRecordState.legendIconHelps)
                legendSection(title: "Why not replayed?", iconHelps: ReplaySectionStatus.allCases.map(\.iconHelp) + ReplayRuleScope.legendIconHelps)
                legendSection(title: "Compare", iconHelps: InteractionDiffSide.allCases.map(\.iconHelp))
            }
            .listStyle(InsetGroupedListStyle())
            .navigationBarTitle(verbatim: "Icons", displayMode: .inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(verbatim: "Done") { dismiss() }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .replayResizableSheetDetents()
    }

    private func legendSection(title: String, iconHelps: [ReplayIconHelp]) -> some View {
        Section {
            ForEach(iconHelps) { iconHelp in
                ReplayIconHelpRow(iconHelp: iconHelp)
                    .padding(.vertical, 4)
            }
        } header: {
            Text(verbatim: title)
        }
    }
}
