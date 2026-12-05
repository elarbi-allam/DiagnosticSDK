import SwiftUI

struct ReplaySessionStatusSection: View {
    let traceTitle: String?
    let servedRecordCount: Int
    let replayableRecordCount: Int
    let onStop: () -> Void

    var body: some View {
        Section {
            HStack(spacing: 14) {
                Image(systemName: "play.fill")
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.purple)
                    .frame(width: 44, height: 44)
                    .background(Color.purple.opacity(0.15), in: Circle())

                VStack(alignment: .leading, spacing: 6) {
                    Text(traceTitle ?? "Replay")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    ProgressView(value: Double(servedRecordCount), total: Double(max(replayableRecordCount, 1)))
                        .tint(.purple)
                        .accessibilityLabel(verbatim: "\(servedRecordCount) of \(replayableRecordCount) recordings served")
                }

                Button(verbatim: "Stop", action: onStop)
                    .font(.subheadline.weight(.bold))
                    .buttonStyle(.borderless)
                    .accessibilityLabel(verbatim: "Stop replay")
            }
            .padding(.vertical, 6)
        }
    }
}

struct ReplayLockedRuleRow: View {
    var body: some View {
        HStack(spacing: 12) {
            ReplayRuleIcon(symbolName: "signpost.right", tint: .gray)
            Text(verbatim: "Method + path")
                .font(.body.weight(.semibold))
            Spacer()
            Image(systemName: "lock.fill")
                .foregroundStyle(.tertiary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(verbatim: "Method and path are always compared")
    }
}

struct ReplaySectionRuleRow: View {
    let sectionRule: ReplaySectionRule
    let onToggle: (Bool) -> Void
    let onAddIgnoredField: () -> Void
    let onRemoveIgnoredField: (ReplayIgnoredField) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                ReplayRuleIcon(symbolName: sectionRule.section.symbolName, tint: sectionRule.isCompared ? sectionRule.section.tint : .gray)
                Text(sectionRule.section.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(sectionRule.isCompared ? .primary : .secondary)
                Spacer()
                Toggle(verbatim: "", isOn: Binding(get: { sectionRule.isCompared }, set: onToggle))
                    .labelsHidden()
                    .accessibilityLabel(verbatim: "Compare \(sectionRule.section.title)")
            }

            if sectionRule.isCompared {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Button(action: onAddIgnoredField) {
                            Label(verbatim: "Ignore a field", systemImage: "plus")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(sectionRule.section.tint)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(sectionRule.section.tint.opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(verbatim: "Choose \(sectionRule.section.title) fields to ignore")

                        ForEach(sectionRule.ignoredFields, id: \.self) { ignoredField in
                            ReplayIgnoredFieldChip(ignoredField: ignoredField) {
                                onRemoveIgnoredField(ignoredField)
                            }
                            .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .padding(.vertical, 1)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.vertical, 4)
    }
}

struct ReplayServingOrderRow: View {
    let servesMatchesInSequence: Bool
    let onToggle: (Bool) -> Void

    var body: some View {
        HStack(spacing: 12) {
            ReplayRuleIcon(symbolName: "list.number", tint: servesMatchesInSequence ? .purple : .gray)
            Text(verbatim: "Serve in sequence")
                .font(.body.weight(.semibold))
            Spacer()
            Toggle(verbatim: "", isOn: Binding(get: { servesMatchesInSequence }, set: onToggle))
                .labelsHidden()
                .accessibilityLabel(verbatim: "Serve matching recordings in sequence")
        }
        .padding(.vertical, 4)
    }
}

private struct ReplayRuleIcon: View {
    let symbolName: String
    let tint: Color

    var body: some View {
        Image(systemName: symbolName)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(tint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct ReplayIgnoredFieldChip: View {
    let ignoredField: ReplayIgnoredField
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 5) {
            if case .endpoint = ignoredField.scope {
                Image(systemName: ignoredField.scope.symbolName)
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
            Text(ignoredField.fieldPattern)
                .font(.caption.monospaced().weight(.medium))
                .lineLimit(1)
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(verbatim: "Compare \(ignoredField.fieldPattern) again")
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(Color(.tertiarySystemFill), in: Capsule())
        .contextMenu {
            if case .endpoint(let endpoint) = ignoredField.scope {
                Label(verbatim: "\(endpoint.method) \(endpoint.path)", systemImage: ignoredField.scope.symbolName)
            }
            Button(action: onRemove) {
                Label(verbatim: "Compare again", systemImage: "eye")
            }
        }
    }
}

struct ReplayRecordRow: View {
    let record: ReplayRecordItem
    let onOpen: () -> Void
    let onToggle: (Bool) -> Void
    let onEditResponse: (ReplayResponseEditorMode) -> Void
    let onRestoreOriginalResponse: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onOpen) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            if record.isEquivalentToPreviousRecord {
                                Image(systemName: "equal.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .accessibilityLabel(verbatim: "Matches like the previous recording")
                            }
                            Text(record.displayName)
                                .font(.body.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .truncationMode(.middle)
                            if record.isResponseModified {
                                Image(systemName: "pencil.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                                    .accessibilityLabel(verbatim: "Modified response")
                            }
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            ReplayMethodBadge(method: record.endpoint.method)
                            Text(record.displayPath)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .truncationMode(.middle)
                        }
                        if let unavailability = record.state.unavailability {
                            Label(unavailability.title, systemImage: unavailability.symbolName)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Spacer(minLength: 6)
                    ReplayRecordStateBadge(state: record.state)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if record.state.unavailability == nil {
                Toggle(verbatim: "", isOn: Binding(get: { record.isEnabled }, set: onToggle))
                    .labelsHidden()
                    .accessibilityLabel(verbatim: "Include in replay")
            }
        }
        .padding(.vertical, 4)
        .opacity(record.isEnabled ? 1 : 0.5)
        .animation(.easeInOut(duration: 0.2), value: record.isEnabled)
        .listRowBackground(ReplayRecordGroupStyle.background(forGroupIndex: record.groupIndex))
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button(action: { onEditResponse(.response) }) {
                Label(verbatim: "Edit", systemImage: "pencil")
            }
            .tint(.orange)
            Button(action: { onEditResponse(.networkFailure) }) {
                Label(verbatim: "Error", systemImage: "exclamationmark.icloud")
            }
            .tint(.red)
            if record.isResponseModified {
                Button(action: onRestoreOriginalResponse) {
                    Label(verbatim: "Original", systemImage: "arrow.uturn.backward")
                }
                .tint(.gray)
            }
        }
    }
}

private struct ReplayRecordStateBadge: View {
    let state: ReplayRecordState

    var body: some View {
        Group {
            if case .served(let count, let latestMissedLiveInteractionID) = state {
                VStack(alignment: .trailing, spacing: 4) {
                    HStack(spacing: 4) {
                        Image(systemName: state.symbolName)
                        Text(verbatim: "\(count)")
                    }
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(state.tint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(state.tint.opacity(0.14), in: Capsule())
                    if latestMissedLiveInteractionID != nil {
                        Image(systemName: ReplayLiveRequestSource.missed.symbolName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(ReplayLiveRequestSource.missed.tint)
                    }
                }
            } else {
                Image(systemName: state.symbolName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(state.tint)
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.accessibilityLabel)
    }
}

struct ReplayEndpointRuleGroupsRow: View {
    let endpointRuleGroups: [ReplayEndpointRuleGroup]
    let onOpen: (ReplayEndpointRuleGroup) -> Void

    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            ForEach(endpointRuleGroups) { endpointRuleGroup in
                Button { onOpen(endpointRuleGroup) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        ReplayMethodBadge(method: endpointRuleGroup.endpoint.method)
                        Text(endpointRuleGroup.endpoint.path)
                            .font(.caption.monospaced())
                            .foregroundStyle(.primary)
                            .lineLimit(2)
                            .truncationMode(.middle)
                        Spacer(minLength: 6)
                        HStack(spacing: 6) {
                            if endpointRuleGroup.hasCustomBase {
                                Image(systemName: "signpost.right")
                                    .accessibilityLabel(verbatim: "Compares only the end of the path")
                            }
                            if endpointRuleGroup.ignoredFieldCount > 0 {
                                HStack(spacing: 3) {
                                    Image(systemName: ReplayFieldRuleState.ignoredAtEndpoint.symbolName)
                                    Text(verbatim: "\(endpointRuleGroup.ignoredFieldCount)")
                                }
                            }
                        }
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.orange)
                            .fixedSize()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(verbatim: "\(endpointRuleGroup.endpoint.method) \(endpointRuleGroup.endpoint.path), \(endpointRuleGroup.ignoredFieldCount) fields ignored")
            }
        } label: {
            HStack(spacing: 12) {
                ReplayRuleIcon(symbolName: ReplayFieldRuleState.ignoredAtEndpoint.symbolName, tint: .orange)
                Text(verbatim: "Endpoint rules")
                    .font(.body.weight(.semibold))
                Spacer()
                Text(verbatim: "\(endpointRuleGroups.count)")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
