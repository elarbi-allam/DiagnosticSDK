import SwiftUI

struct NetworkInteractionPagedDetailView<Detail: View>: View {
    let interactionIDs: () -> [String]
    @ViewBuilder let detail: (String) -> Detail

    @State private var currentInteractionID: String

    init(interactionIDs: @escaping () -> [String], initialInteractionID: String, @ViewBuilder detail: @escaping (String) -> Detail) {
        self.interactionIDs = interactionIDs
        self.detail = detail
        _currentInteractionID = State(initialValue: initialInteractionID)
    }

    var body: some View {
        let neighbours = interactionIDs().neighbours(of: currentInteractionID)
        return detail(currentInteractionID)
            .id(currentInteractionID)
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button { show(neighbours.previous) } label: {
                        Image(systemName: "chevron.up")
                    }
                    .disabled(neighbours.previous == nil)
                    .accessibilityLabel(verbatim: "Previous request")
                    Button { show(neighbours.next) } label: {
                        Image(systemName: "chevron.down")
                    }
                    .disabled(neighbours.next == nil)
                    .accessibilityLabel(verbatim: "Next request")
                }
            }
    }

    private func show(_ interactionID: String?) {
        guard let interactionID else { return }
        currentInteractionID = interactionID
    }
}

extension Array where Element == DiagnosticSessionSnapshot.Screen {
    var displayedInteractionIDs: [String] {
        flatMap { screen in screen.interactions.reversed().map(\.id) }
    }
}

extension Array where Element: Equatable {
    func neighbours(of element: Element) -> (previous: Element?, next: Element?) {
        guard let index = firstIndex(of: element) else { return (nil, nil) }
        let previous = index > startIndex ? self[index - 1] : nil
        let next = index + 1 < endIndex ? self[index + 1] : nil
        return (previous, next)
    }
}
