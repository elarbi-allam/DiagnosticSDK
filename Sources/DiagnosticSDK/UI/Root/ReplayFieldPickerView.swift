import SwiftUI
import UIKit

struct ReplayFieldPickerView: View {
    let section: ReplayMatchingSection
    @ObservedObject var viewModel: ReplayConfigurationViewModel
    @State private var searchText = ""
    @Environment(\.dismiss) private var dismiss

    private var visibleOccurrences: [ReplayFieldOccurrence] {
        let needle = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let occurrences = viewModel.fieldOccurrences(in: section)
        guard !needle.isEmpty else { return occurrences }
        return occurrences.filter { $0.fieldPattern.lowercased().contains(needle) }
    }

    var body: some View {
        NavigationView {
            Group {
                if viewModel.fieldOccurrences(in: section).isEmpty {
                    DiagnosticEmptyStateView(
                        title: "No \(section.title.lowercased()) fields",
                        systemImage: section.symbolName,
                        message: "The recordings carry nothing to ignore here."
                    )
                } else {
                    List {
                        Section {
                            ForEach(visibleOccurrences) { occurrence in
                                fieldRow(for: occurrence)
                            }
                        } header: {
                            HStack(spacing: 16) {
                                Label("Compared", systemImage: "eye")
                                    .foregroundStyle(.green)
                                Label("Ignored", systemImage: "eye.slash")
                                    .foregroundStyle(.orange)
                            }
                            .font(.caption.weight(.semibold))
                            .textCase(nil)
                        }
                    }
                    .listStyle(InsetGroupedListStyle())
                    .searchable(text: $searchText)
                }
            }
            .navigationBarTitle(section.title, displayMode: .inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .replayResizableSheetDetents()
    }

    private func fieldRow(for occurrence: ReplayFieldOccurrence) -> some View {
        let isIgnored = viewModel.isIgnoredEverywhere(occurrence.fieldPattern, in: section)
        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                viewModel.toggleIgnoredEverywhere(occurrence.fieldPattern, in: section)
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(occurrence.fieldPattern == ReplayRequestDescription.wholeBodyFieldKey ? "Whole body" : occurrence.fieldPattern)
                        .font(.footnote.monospaced().weight(.semibold))
                        .strikethrough(isIgnored)
                        .foregroundStyle(isIgnored ? .secondary : .primary)
                    if !occurrence.sampleValue.isEmpty {
                        Text(occurrence.sampleValue)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer(minLength: 8)
                if occurrence.occurrenceCount > 1 {
                    Text("×\(occurrence.occurrenceCount)")
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
                Image(systemName: isIgnored ? "eye.slash.circle.fill" : "eye.circle")
                    .font(.title2)
                    .foregroundStyle(isIgnored ? Color.orange : Color.green)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(isIgnored ? Color.orange.opacity(0.08) : nil)
        .accessibilityLabel(occurrence.fieldPattern)
        .accessibilityValue(isIgnored ? "Ignored" : "Compared")
        .accessibilityHint("Toggles whether replay compares this field")
    }
}
