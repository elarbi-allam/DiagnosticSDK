import SwiftUI
import UIKit

struct ReplayFieldPickerView: View {
    let section: ReplayMatchingSection
    @ObservedObject var viewModel: ReplayConfigurationViewModel
    @State private var searchText = ""
    @Environment(\.dismiss) private var dismiss

    private func visibleOccurrences(among occurrences: [ReplayFieldOccurrence]) -> [ReplayFieldOccurrence] {
        let needle = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return occurrences }
        return occurrences.filter { $0.fieldPattern.lowercased().contains(needle) }
    }

    var body: some View {
        let occurrences = viewModel.fieldOccurrences(in: section)
        let visibleOccurrences = visibleOccurrences(among: occurrences)
        return NavigationView {
            List {
                if let manualFieldPattern = ReplayFieldCatalog.manualFieldPattern(from: searchText, in: section, excluding: occurrences) {
                    Section {
                        ReplayManualFieldRow(fieldPattern: manualFieldPattern, tint: section.tint) {
                            UISelectionFeedbackGenerator().selectionChanged()
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                viewModel.ignoreEverywhere(manualFieldPattern, in: section)
                            }
                        }
                    }
                }

                if visibleOccurrences.isEmpty {
                    if searchText.isEmpty {
                        ReplayFieldPickerEmptyHint(section: section)
                    }
                } else {
                    Section {
                        ForEach(visibleOccurrences) { occurrence in
                            fieldRow(for: occurrence)
                        }
                    } header: {
                        HStack(spacing: 16) {
                            Label(verbatim: "Compared", systemImage: "eye")
                                .foregroundStyle(.green)
                            Label(verbatim: "Ignored", systemImage: "eye.slash")
                                .foregroundStyle(Color.diagnosticWarningText)
                        }
                        .font(.caption.weight(.semibold))
                        .textCase(nil)
                    }
                }
            }
            .listStyle(InsetGroupedListStyle())
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: Text(verbatim: "Search or type a field"))
            .textInputAutocapitalization(.never)
            .disableAutocorrection(true)
            .navigationBarTitle(section.title, displayMode: .inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(verbatim: "Done") { dismiss() }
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
                    Text(verbatim: "×\(occurrence.occurrenceCount)")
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
        .accessibilityValue(verbatim: isIgnored ? "Ignored" : "Compared")
        .accessibilityHint(verbatim: "Toggles whether replay compares this field")
    }
}

private struct ReplayManualFieldRow: View {
    let fieldPattern: String
    let tint: Color
    let onIgnore: () -> Void

    var body: some View {
        Button(action: onIgnore) {
            HStack(spacing: 12) {
                Image(systemName: "plus.circle.fill")
                    .font(.title2)
                    .foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text(fieldPattern)
                        .font(.footnote.monospaced().weight(.semibold))
                    Text(verbatim: "Not in the recordings")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                ReplayIgnoreCapsule(symbolName: "eye.slash")
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(verbatim: "Ignore \(fieldPattern) everywhere")
    }
}

private struct ReplayFieldPickerEmptyHint: View {
    let section: ReplayMatchingSection

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: section.symbolName)
                .font(.title3)
                .foregroundStyle(.tertiary)
            Text(verbatim: "No \(section.title.lowercased()) fields recorded. Type a name to ignore it.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 6)
    }
}
