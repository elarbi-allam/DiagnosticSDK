import SwiftUI

enum DiagnosticRootTab: Hashable {
    case live
    case history
    case replay
}

struct DiagnosticRootTabSelector {
    fileprivate let select: (DiagnosticRootTab) -> Void

    func callAsFunction(_ tab: DiagnosticRootTab) {
        select(tab)
    }
}

private struct DiagnosticRootTabSelectorKey: EnvironmentKey {
    static let defaultValue: DiagnosticRootTabSelector? = nil
}

extension EnvironmentValues {
    var diagnosticRootTabSelector: DiagnosticRootTabSelector? {
        get { self[DiagnosticRootTabSelectorKey.self] }
        set { self[DiagnosticRootTabSelectorKey.self] = newValue }
    }
}

struct DiagnosticRootTabView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab = DiagnosticRootTab.live
    @ObservedObject private var comparisonSelection = InteractionComparisonSelection.shared

    var body: some View {
        TabView(selection: $selectedTab) {
            tabContent(title: "Live") { LiveSessionView() }
                .tabItem {
                    Label(verbatim: "Live", systemImage: "waveform.path.ecg")
                }
                .tag(DiagnosticRootTab.live)

            tabContent(title: "History") { SessionHistoryView() }
                .tabItem {
                    Label(verbatim: "History", systemImage: "clock.arrow.circlepath")
                }
                .tag(DiagnosticRootTab.history)

            tabContent(title: "Replay") { ReplayConfigurationView() }
                .tabItem {
                    Label(verbatim: "Replay", systemImage: "play.rectangle.on.rectangle")
                }
                .tag(DiagnosticRootTab.replay)
        }
        .environment(\.diagnosticRootTabSelector, DiagnosticRootTabSelector { selectedTab = $0 })
        .interactionComparisonHost()
        .onAppear {
            ReplayGlobalIndicatorCoordinator.shared.start()
        }
        .onDisappear {
            ReplayGlobalIndicatorCoordinator.shared.stop()
        }
    }

    private func tabContent<Content: View>(title: String, @ViewBuilder _ content: () -> Content) -> some View {
        NavigationView {
            content()
                .navigationBarTitle(Text(verbatim: title), displayMode: .inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            dismiss()
                        } label: {
                            Text(verbatim: "Close").bold()
                        }
                    }
                }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            InteractionComparisonBar()
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: comparisonSelection.selectedInteraction?.id)
    }
}
