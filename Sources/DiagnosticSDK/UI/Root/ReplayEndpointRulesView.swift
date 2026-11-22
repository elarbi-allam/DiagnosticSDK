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

                if let baseURL = viewModel.baseURL {
                    ReplayBaseURLSection(
                        baseURL: baseURL,
                        route: viewModel.route,
                        hasCustomBaseURL: viewModel.hasCustomBaseURL,
                        error: viewModel.baseURLError,
                        onApply: { typedText in
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { viewModel.applyBaseURL(typedText) }
                        },
                        onReset: {
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { viewModel.resetBaseURL() }
                        }
                    )
                }

                ForEach(viewModel.sectionRules) { sectionRule in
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
                }
            }
            .listStyle(InsetGroupedListStyle())
            .navigationBarTitle("Matching", displayMode: .inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    if let recordedInteraction = viewModel.recordedInteraction {
                        NavigationLink {
                            NetworkInteractionDetailView(archivedInteraction: recordedInteraction)
                        } label: {
                            Image(systemName: "doc.text.magnifyingglass")
                        }
                        .accessibilityLabel("Open recorded request details")
                    }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .replayResizableSheetDetents(opensExpanded: true)
    }
}

private struct ReplayEndpointRulesHeader: View {
    let endpoint: ReplayEndpoint
    let endpointIgnoredFieldCount: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                ReplayMethodBadge(method: endpoint.method)
                Text(endpoint.path)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(3)
                    .truncationMode(.middle)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if endpointIgnoredFieldCount > 0 {
                Label("\(endpointIgnoredFieldCount)", systemImage: ReplayRuleScope.endpoint(endpoint).symbolName)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.orange)
                    .accessibilityLabel("\(endpointIgnoredFieldCount) fields ignored on this endpoint only")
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
                    if let sampleValue = fieldRule.sampleValue, !sampleValue.isEmpty {
                        Text(sampleValue)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    } else if fieldRule.sampleValue == nil {
                        Text("Not in this recording")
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
        .accessibilityHint(fieldRule.state == .ignoredEverywhere ? "Ignored by a general rule" : "Toggles ignoring this field on this endpoint")
    }

    private var fieldTitle: String {
        fieldRule.fieldPattern == ReplayRequestDescription.wholeBodyFieldKey ? "Whole body" : fieldRule.fieldPattern
    }
}

private struct ReplayManualEndpointFieldRow: View {
    @Binding var typedFieldName: String
    let ignorableFieldPattern: String?
    let onIgnore: (String) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus.circle.fill")
                .foregroundStyle(.tertiary)
            TextField("Field to ignore here", text: $typedFieldName)
                .font(.footnote.monospaced())
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .submitLabel(.done)
                .onSubmit {
                    if let ignorableFieldPattern { onIgnore(ignorableFieldPattern) }
                }
            if let ignorableFieldPattern {
                Button {
                    onIgnore(ignorableFieldPattern)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: ReplayFieldRuleState.ignoredAtEndpoint.symbolName)
                        Text("Ignore")
                    }
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.orange, in: Capsule())
                    .fixedSize()
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Ignore \(ignorableFieldPattern) on this endpoint")
            }
        }
    }
}

private struct ReplayBaseURLSection: View {
    let baseURL: ReplayBaseURL
    let route: String
    let hasCustomBaseURL: Bool
    let error: ReplayBaseURLError?
    let onApply: (String) -> Void
    let onReset: () -> Void

    @State private var typedBaseURL = ""
    @FocusState private var isEditing: Bool

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    TextField("Base URL", text: $typedBaseURL)
                        .font(.footnote.monospaced())
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .submitLabel(.done)
                        .focused($isEditing)
                        .onSubmit { onApply(typedBaseURL) }
                    if hasCustomBaseURL {
                        Button(action: onReset) {
                            Image(systemName: "arrow.uturn.backward.circle.fill")
                                .font(.title3)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Use the server as base URL")
                    }
                }
                HStack(spacing: 4) {
                    Image(systemName: "arrow.turn.down.right")
                        .foregroundStyle(.tertiary)
                    Text(route)
                        .font(.footnote.monospaced().weight(.semibold))
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Compared route \(route)")
                if let error {
                    Label(error.message, systemImage: "exclamationmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .padding(.vertical, 4)
        } header: {
            HStack(spacing: 6) {
                Image(systemName: "link.circle")
                Text("Base URL")
            }
            .textCase(nil)
        } footer: {
            Text(hasCustomBaseURL
                 ? "Any request ending with this route is compared to this recording."
                 : "Type a longer base, like the server plus a folder, to compare only what follows it.")
        }
        .onAppear { typedBaseURL = baseURL.displayText }
        .onChange(of: baseURL) { newBaseURL in
            if !isEditing { typedBaseURL = newBaseURL.displayText }
        }
    }
}

private extension ReplayBaseURLError {
    var message: String {
        switch self {
        case .notAURL: return "Not a valid URL"
        case .otherServer: return "Use the recorded server"
        case .notAPrefixOfThePath: return "Must be the start of the recorded path"
        case .leavesNoRoute: return "Leave at least one path segment"
        }
    }
}
