import SwiftUI

enum DiagnosticRootTab: Hashable {
    case live
    case history
    case replay
    case captures
}

enum DiagnosticDashboardDestination {
    case live
    case captures
    case capture(ScreenshotActionRequest)

    var tab: DiagnosticRootTab {
        switch self {
        case .live: return .live
        case .captures, .capture: return .captures
        }
    }

    var screenshotActionRequest: ScreenshotActionRequest? {
        switch self {
        case .live, .captures: return nil
        case .capture(let request): return request
        }
    }
}

struct DiagnosticDashboardRoute {
    let id = UUID()
    let destination: DiagnosticDashboardDestination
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
    @State private var selectedTab: DiagnosticRootTab
    @ObservedObject private var comparisonSelection = InteractionComparisonSelection.shared
    private let route: DiagnosticDashboardRoute

    init(route: DiagnosticDashboardRoute) {
        _selectedTab = State(initialValue: route.destination.tab)
        self.route = route
    }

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

            if DiagnosticConfiguration.current.isScreenshotCaptureEnabled {
                tabContent(title: "Captures") { CapturesView(actionRequest: route.destination.screenshotActionRequest) }
                    .tabItem {
                        Label(verbatim: "Captures", systemImage: "camera.viewfinder")
                    }
                    .tag(DiagnosticRootTab.captures)
            }
        }
        .environment(\.diagnosticRootTabSelector, DiagnosticRootTabSelector { selectedTab = $0 })
        .interactionComparisonHost()
        .onChange(of: route.id) { _ in selectedTab = route.destination.tab }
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
