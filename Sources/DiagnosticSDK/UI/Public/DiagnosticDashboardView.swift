import SwiftUI

public struct DiagnosticDashboardView: View {
    private let route: DiagnosticDashboardRoute

    public init() {
        self.init(destination: .live)
    }

    init(destination: DiagnosticDashboardDestination) {
        route = DiagnosticDashboardRoute(destination: destination)
    }
    
    public var body: some View {
        // One NavigationView per tab (not wrapping the whole TabView) avoids broken pops
        // from NavigationLink detail screens on iOS 15.
        DiagnosticRootTabView(route: route)
    }
}
