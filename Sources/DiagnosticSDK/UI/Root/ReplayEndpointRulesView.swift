import SwiftUI
import UIKit

struct ReplayEndpointRulesView: View {
    @StateObject private var viewModel: ReplayEndpointRulesViewModel
    @Environment(\.dismiss) private var dismiss

    init(target: ReplayEndpointRulesTarget) {
        _viewModel = StateObject(wrappedValue: ReplayEndpointRulesViewModel(target: target))
    }

    var body: some View {
        NavigationView {
            List {
                Section {
                    ReplayEndpointRulesHeader(
                        endpoint: viewModel.endpoint,
                        endpointIgnoredFieldCount: viewModel.endpointIgnoredFieldCount
                    )
                } footer: {
                    ReplayFieldRuleLegend()
                }

                if viewModel.selectedTab == .path, let recordedPath = viewModel.recordedPath {
                    ReplayComparedPathSection(
                        recordedPath: recordedPath,
                        method: viewModel.endpoint.method,
                        onAddSegmentToBase: {
                            UISelectionFeedbackGenerator().selectionChanged()
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { viewModel.addNextSegmentToBase() }
                        },
                        onRemoveSegmentFromBase: {
                            UISelectionFeedbackGenerator().selectionChanged()
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { viewModel.removeLastSegmentFromBase() }
                        }
                    )
                }

                if let sectionRule = viewModel.selectedSectionRule {
                    ReplayEndpointSectionRulesSection(
                        sectionRule: sectionRule,
                        manuallyIgnorableFieldPattern: { typedText in
                            viewModel.manuallyIgnorableFieldPattern(from: typedText, in: sectionRule.section)
                        },
                        onToggleIgnoredAtEndpoint: { fieldPattern in
                            UISelectionFeedbackGenerator().selectionChanged()
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                viewModel.toggleIgnoredAtEndpoint(fieldPattern, in: sectionRule.section)
                            }
                        },
                        onIgnoreAtEndpoint: { fieldPattern in
                            UISelectionFeedbackGenerator().selectionChanged()
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                                viewModel.ignoreAtEndpoint(fieldPattern, in: sectionRule.section)
                            }
                        }
                    )
                    .id(sectionRule.section)
                }
            }
            .selectsAdjacentTabOnHorizontalSwipe($viewModel.selectedTab, among: viewModel.availableTabs)
            .safeAreaInset(edge: .top, spacing: 0) {
                tabPicker
            }
            .listStyle(InsetGroupedListStyle())
            .navigationBarTitle(verbatim: "Endpoint rules", displayMode: .inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(verbatim: "Done") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarLeading) {
                    if let recordedInteraction = viewModel.recordedInteraction {
                        NavigationLink {
                            NetworkInteractionDetailView(archivedInteraction: recordedInteraction, comparisonOrigin: .activeReplayRecording())
                        } label: {
                            Text(verbatim: "Recording")
                        }
                        .accessibilityHint(verbatim: "Shows the recorded request")
                    }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .interactionComparisonHost()
        .replayResizableSheetDetents(opensExpanded: true)
    }

    private var tabPicker: some View {
        Picker(verbatim: "Section", selection: $viewModel.selectedTab) {
            ForEach(viewModel.availableTabs, id: \.self) { tab in
                Text(verbatim: tab.title).tag(tab)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

private struct ReplayEndpointRulesHeader: View {
    let endpoint: ReplayEndpoint
    let endpointIgnoredFieldCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ReplayEndpointHeader(endpoint: endpoint)
            if endpointIgnoredFieldCount > 0 {
                Label(verbatim: "\(endpointIgnoredFieldCount)", systemImage: ReplayRuleScope.endpoint(endpoint).symbolName)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.diagnosticWarningText)
                    .accessibilityLabel(verbatim: "\(endpointIgnoredFieldCount) fields ignored on this endpoint only")
            }
        }
        .padding(.vertical, 4)
    }
}

private struct ReplayFieldRuleLegend: View {
    var body: some View {
        HStack(spacing: 14) {
            ForEach([ReplayFieldRuleState.compared, .ignoredEverywhere, .ignoredAtEndpoint], id: \.self) { state in
                Label(state.legendTitle, systemImage: state.symbolName)
                    .foregroundStyle(state.tint)
            }
        }
        .font(.caption.weight(.semibold))
    }
}

private struct ReplayEndpointSectionRulesSection: View {
    let sectionRule: ReplayEndpointSectionRules
    let manuallyIgnorableFieldPattern: (String) -> String?
    let onToggleIgnoredAtEndpoint: (String) -> Void
    let onIgnoreAtEndpoint: (String) -> Void

    @State private var typedFieldName = ""

    var body: some View {
        Section {
            switch sectionRule.availability {
            case .notCompared:
                ReplaySectionNoticeRow(symbolName: "minus.circle", text: "Not compared. Turn it on in Match on.")
            case .notComparable:
                ReplaySectionNoticeRow(symbolName: "questionmark.circle", text: "This body can't be compared.")
            case .compared:
                ForEach(sectionRule.fieldRules) { fieldRule in
                    ReplayEndpointFieldRuleRow(fieldRule: fieldRule) {
                        onToggleIgnoredAtEndpoint(fieldRule.fieldPattern)
                    }
                }
                ReplayManualEndpointFieldRow(
                    typedFieldName: $typedFieldName,
                    ignorableFieldPattern: manuallyIgnorableFieldPattern(typedFieldName),
                    onIgnore: { fieldPattern in
                        onIgnoreAtEndpoint(fieldPattern)
                        typedFieldName = ""
                    }
                )
            }
        } header: {
            Label(sectionRule.section.title, systemImage: sectionRule.section.symbolName)
                .foregroundStyle(sectionRule.availability == .compared ? sectionRule.section.tint : .secondary)
                .textCase(nil)
        }
    }
}

private struct ReplaySectionNoticeRow: View {
    let symbolName: String
    let text: String

    var body: some View {
        Label(text, systemImage: symbolName)
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }
}

private struct ReplayEndpointFieldRuleRow: View {
    let fieldRule: ReplayEndpointFieldRule
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(fieldTitle)
                        .font(.footnote.monospaced().weight(.semibold))
                        .strikethrough(fieldRule.state != .compared)
                        .foregroundStyle(fieldRule.state == .compared ? .primary : .secondary)
                    if fieldRule.state == .ignoredEverywhere {
                        Text(verbatim: "Ignored everywhere · change it in Match on")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if let sampleValue = fieldRule.sampleValue, !sampleValue.isEmpty {
                        Text(sampleValue)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else if fieldRule.sampleValue == nil {
                        Text(verbatim: "Not in this recording")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
                Spacer(minLength: 8)
                Image(systemName: fieldRule.state.symbolName)
                    .font(.title3)
                    .foregroundStyle(fieldRule.state.tint)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(fieldRule.state == .ignoredEverywhere)
        .listRowBackground(fieldRule.state == .ignoredAtEndpoint ? Color.orange.opacity(0.08) : nil)
        .accessibilityLabel(fieldTitle)
        .accessibilityValue(fieldRule.state.legendTitle)
        .accessibilityHint(verbatim: fieldRule.state == .ignoredEverywhere ? "Ignored by a general rule" : "Toggles ignoring this field on this endpoint")
    }

    private var fieldTitle: String {
        fieldRule.fieldPattern == ReplayRequestDescription.wholeBodyFieldKey ? "Whole body" : fieldRule.fieldPattern
    }
}

private struct ReplayManualEndpointFieldRow: View {
    @Binding var typedFieldName: String
    let ignorableFieldPattern: String?
    let onIgnore: (String) -> Void

    @FocusState private var isTyping: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus.circle.fill")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
            TextField(verbatim: "Add a field to ignore here", text: $typedFieldName)
                .font(.footnote.monospaced())
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .submitLabel(.done)
                .focused($isTyping)
                .onSubmit {
                    if let ignorableFieldPattern { onIgnore(ignorableFieldPattern) }
                }
            if let ignorableFieldPattern {
                Button {
                    onIgnore(ignorableFieldPattern)
                } label: {
                    ReplayIgnoreCapsule(symbolName: ReplayFieldRuleState.ignoredAtEndpoint.symbolName)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(verbatim: "Ignore \(ignorableFieldPattern) on this endpoint")
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { isTyping = true }
    }
}

private struct ReplayComparedPathSection: View {
    let recordedPath: ReplayRecordedPath
    let method: String
    let onAddSegmentToBase: () -> Void
    let onRemoveSegmentFromBase: () -> Void

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: "Base URL · not compared")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(verbatim: recordedPath.baseURL)
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    if let segmentRemovableFromBase = recordedPath.segmentRemovableFromBase {
                        baseEditButton(title: "Remove /\(segmentRemovableFromBase)", systemImage: "minus.circle.fill", action: onRemoveSegmentFromBase)
                    }
                    if let segmentAddableToBase = recordedPath.segmentAddableToBase {
                        baseEditButton(title: "Add /\(segmentAddableToBase)", systemImage: "plus.circle.fill", action: onAddSegmentToBase)
                    }
                }
            }
            .padding(.vertical, 6)

            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: "Path · compared")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                Text(verbatim: recordedPath.route)
                    .font(.footnote.monospaced().weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 6)
            .accessibilityElement(children: .combine)
        } header: {
            Label(verbatim: "Request URL", systemImage: "signpost.right")
                .textCase(nil)
        } footer: {
            Text(verbatim: recordedPath.isComparedFromStart
                 ? "The whole path must match. Add segments to the base to ignore a version or an environment prefix."
                 : "Any \(method) request whose path ends with \(recordedPath.route) uses this recording.")
        }
    }

    private func baseEditButton(title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(verbatim: title, systemImage: systemImage)
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.accentColor.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.borderless)
    }
}
