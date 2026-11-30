import Foundation
import Combine

@MainActor
final class InteractionComparisonSelection: ObservableObject {
    static let shared = InteractionComparisonSelection()

    @Published private(set) var selectedInteraction: ComparedInteraction?

    func select(_ comparedInteraction: ComparedInteraction) {
        selectedInteraction = comparedInteraction
    }

    func clear() {
        selectedInteraction = nil
    }

    func isSelected(comparedInteractionID: String) -> Bool {
        selectedInteraction?.id == comparedInteractionID
    }

    func comparison(with reference: ComparableInteractionReference) -> InteractionComparison? {
        guard let selectedInteraction, selectedInteraction.id != reference.comparedInteractionID else { return nil }
        return reference.makeComparedInteraction().flatMap(comparison(with:))
    }

    func comparison(with comparedInteraction: ComparedInteraction) -> InteractionComparison? {
        guard let selectedInteraction, selectedInteraction.id != comparedInteraction.id else { return nil }
        return InteractionComparison(top: selectedInteraction, bottom: comparedInteraction)
    }
}
