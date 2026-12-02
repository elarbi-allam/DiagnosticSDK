import SwiftUI
import UIKit

private struct InteractionComparisonPresenterKey: EnvironmentKey {
    static let defaultValue: ((InteractionComparison) -> Void)? = nil
}

extension EnvironmentValues {
    var interactionComparisonPresenter: ((InteractionComparison) -> Void)? {
        get { self[InteractionComparisonPresenterKey.self] }
        set { self[InteractionComparisonPresenterKey.self] = newValue }
    }
}

extension View {
    func interactionComparisonHost() -> some View {
        modifier(InteractionComparisonHostModifier())
    }

    func comparableInteraction(_ reference: ComparableInteractionReference, opensComparisonOnTap: Bool = true) -> some View {
        modifier(ComparableInteractionModifier(reference: reference, opensComparisonOnTap: opensComparisonOnTap))
    }
}

private struct InteractionComparisonHostModifier: ViewModifier {
    @State private var presentedComparison: InteractionComparison?

    func body(content: Content) -> some View {
        content
            .environment(\.interactionComparisonPresenter) { presentedComparison = $0 }
            .sheet(item: $presentedComparison) { comparison in
                InteractionComparisonSheet(comparison: comparison)
            }
    }
}

private struct InteractionComparisonSheet: View {
    let comparison: InteractionComparison

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            InteractionDiffView(comparison: comparison)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button(verbatim: "Done") { dismiss() }
                    }
                }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .replayIconLegendHost()
    }
}

struct ComparableInteractionReference {
    let interactionID: String
    let origin: ComparedInteractionOrigin
    let payload: () -> NetworkInteraction?

    var comparedInteractionID: String {
        origin.comparedInteractionID(ofInteractionID: interactionID)
    }

    func makeComparedInteraction() -> ComparedInteraction? {
        payload().map { ComparedInteraction(interaction: $0, origin: origin) }
    }
}

private struct ComparableInteractionModifier: ViewModifier {
    private static let selectedMarkerWidth: CGFloat = 3

    let reference: ComparableInteractionReference
    let opensComparisonOnTap: Bool

    @ObservedObject private var selection = InteractionComparisonSelection.shared
    @Environment(\.interactionComparisonPresenter) private var presentComparison

    func body(content: Content) -> some View {
        let isSelected = selection.isSelected(comparedInteractionID: reference.comparedInteractionID)
        content
            .overlay {
                if opensComparisonOnTap, selection.selectedInteraction != nil, !isSelected, presentComparison != nil {
                    Button(action: compareWithSelection) {
                        Color.clear.contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(verbatim: "Compare with the selected request")
                }
            }
            .overlay(alignment: .leading) {
                if isSelected {
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: Self.selectedMarkerWidth)
                        .padding(.vertical, 2)
                        .offset(x: -12)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityValue(isSelected ? Text(verbatim: "Selected for compare") : Text(verbatim: ""))
            .contextMenu {
                InteractionComparisonMenuItems(
                    reference: reference,
                    isSelected: isSelected,
                    hasSelection: selection.selectedInteraction != nil,
                    presentComparison: presentComparison
                )
            }
    }

    private func compareWithSelection() {
        guard let comparison = selection.comparison(with: reference) else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        presentComparison?(comparison)
    }
}

struct InteractionComparisonMenuItems: View {
    let reference: ComparableInteractionReference
    let isSelected: Bool
    let hasSelection: Bool
    let presentComparison: ((InteractionComparison) -> Void)?

    var body: some View {
        if !hasSelection {
            Button(action: selectForComparison) {
                Label(verbatim: "Select for Compare", systemImage: "checkmark.circle")
            }
        } else if isSelected {
            Button(role: .destructive, action: InteractionComparisonSelection.shared.clear) {
                Label(verbatim: "Clear Selection", systemImage: "xmark.circle")
            }
        } else {
            if presentComparison != nil {
                Button(action: compareWithSelection) {
                    Label(verbatim: "Compare with Selected", systemImage: "rectangle.split.1x2")
                }
                Divider()
            }
            Button(action: selectForComparison) {
                Label(verbatim: "Select Instead", systemImage: "checkmark.circle")
            }
        }
    }

    private func selectForComparison() {
        guard let comparedInteraction = reference.makeComparedInteraction() else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        InteractionComparisonSelection.shared.select(comparedInteraction)
    }

    private func compareWithSelection() {
        guard let comparison = InteractionComparisonSelection.shared.comparison(with: reference) else { return }
        presentComparison?(comparison)
    }
}
