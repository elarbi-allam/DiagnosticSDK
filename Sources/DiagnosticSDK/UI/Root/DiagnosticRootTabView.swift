import SwiftUI

struct DiagnosticRootTabView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        TabView {
            NavigationView {
                LiveSessionView()
                    .navigationBarTitle(verbatim: "Diagnostic", displayMode: .inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button {
                                dismiss()
                            } label: {
                                Text(verbatim: "Fermer").bold()
                            }
                        }
                    }
            }
            .navigationViewStyle(StackNavigationViewStyle())
            .tabItem {
                Label(verbatim: "Live", systemImage: "waveform.path.ecg")
            }
            
            NavigationView {
                SessionHistoryView()
                    .navigationBarTitle(verbatim: "Diagnostic", displayMode: .inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button {
                                dismiss()
                            } label: {
                                Text(verbatim: "Fermer").bold()
                            }
                        }
                    }
            }
            .navigationViewStyle(StackNavigationViewStyle())
            .tabItem {
                Label(verbatim: "History", systemImage: "clock.arrow.circlepath")
            }

            NavigationView {
                ReplayConfigurationView()
                    .navigationBarTitle(verbatim: "Diagnostic", displayMode: .inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button {
                                dismiss()
                            } label: {
                                Text(verbatim: "Fermer").bold()
                            }
                        }
                    }
            }
            .navigationViewStyle(StackNavigationViewStyle())
            .tabItem {
                Label(verbatim: "Replay", systemImage: "play.rectangle.on.rectangle")
            }
        }
        .onAppear {
            ReplayGlobalIndicatorCoordinator.shared.start()
        }
        .onDisappear {
            ReplayGlobalIndicatorCoordinator.shared.stop()
        }
    }
}
