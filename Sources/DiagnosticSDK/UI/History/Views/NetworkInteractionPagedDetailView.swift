import SwiftUI

struct NetworkInteractionPagedDetailView<Detail: View>: View {
    let interactionIDs: [String]
    @ViewBuilder let detail: (String) -> Detail

    @State private var currentInteractionID: String

    init(interactionIDs: [String], initialInteractionID: String, @ViewBuilder detail: @escaping (String) -> Detail) {
        self.interactionIDs = interactionIDs
        self.detail = detail
        _currentInteractionID = State(initialValue: initialInteractionID)
    }

    var body: some View {
        detail(currentInteractionID)
            .id(currentInteractionID)
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button(action: showPreviousInteraction) {
                        Image(systemName: "chevron.up")
                    }
                    .disabled(previousInteractionID == nil)
                    .accessibilityLabel(verbatim: "Previous request")
                    Button(action: showNextInteraction) {
                        Image(systemName: "chevron.down")
                    }
                    .disabled(nextInteractionID == nil)
                    .accessibilityLabel(verbatim: "Next request")
                }
            }
    }

    private var currentIndex: Int? {
        interactionIDs.firstIndex(of: currentInteractionID)
    }

    private var previousInteractionID: String? {
        guard let currentIndex, currentIndex > interactionIDs.startIndex else { return nil }
        return interactionIDs[currentIndex - 1]
    }

    private var nextInteractionID: String? {
        guard let currentIndex, currentIndex + 1 < interactionIDs.endIndex else { return nil }
        return interactionIDs[currentIndex + 1]
    }

    private func showPreviousInteraction() {
        guard let previousInteractionID else { return }
        currentInteractionID = previousInteractionID
    }

    private func showNextInteraction() {
        guard let nextInteractionID else { return }
        currentInteractionID = nextInteractionID
    }
}

extension Array where Element == DiagnosticSessionSnapshot.Screen {
    var displayedInteractionIDs: [String] {
        flatMap { screen in screen.interactions.reversed().map(\.id) }
    }
}
