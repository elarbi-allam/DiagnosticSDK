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
    let onEditResponse: () -> Void
    let onRestoreOriginalResponse: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onOpen) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    ReplayRecordStateSymbol(state: record.state)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text(record.displayName)
                                .font(.subheadline.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        recordingDetails
                            .font(.caption.monospacedDigit())
                        HStack(spacing: 6) {
                            ReplayRecordStateTag(state: record.state)
                            if record.isResponseModified {
                                ReplayModifiedTag()
                            }
                            if record.isEquivalentToPreviousRecord {
                                Text(verbatim: "Same match as above")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if let unavailability = record.state.unavailability {
                            Text(unavailability.title)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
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
        .padding(.vertical, 2)
        .opacity(record.isEnabled ? 1 : 0.45)
        .animation(.easeInOut(duration: 0.2), value: record.isEnabled)
        .contextMenu {
            Button(action: onEditResponse) {
                Label(verbatim: "Edit Response", systemImage: "pencil")
            }
            if record.isResponseModified {
                Button(action: onRestoreOriginalResponse) {
                    Label(verbatim: "Restore Original Response", systemImage: "arrow.uturn.backward")
                }
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button(action: onEditResponse) {
                Label(verbatim: "Edit", systemImage: "pencil")
            }
            .tint(.accentColor)
            if record.isResponseModified {
                Button(action: onRestoreOriginalResponse) {
                    Label(verbatim: "Original", systemImage: "arrow.uturn.backward")
                }
                .tint(Color(.systemGray2))
            }
        }
    }

    private var recordingDetails: Text {
        let time = Text(verbatim: record.originalInteraction.startedAt.formatted(date: .omitted, time: .standard))
            .foregroundColor(.secondary)
        guard let status = record.originalInteraction.response?.status, status > 0 else { return time }
        return Text(verbatim: "\(status)").fontWeight(.semibold).foregroundColor(HTTPStatusCodeStyle.tint(of: status))
            + Text(verbatim: " · ").foregroundColor(.secondary)
            + time
    }
}

struct ReplayRecordGroupHeader: View {
    let endpoint: ReplayEndpoint
    let recordCount: Int

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            ReplayMethodBadge(method: endpoint.method)
            Text(endpoint.path)
                .font(.caption.monospaced().weight(.medium))
                .foregroundColor(Color(.label))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Text(verbatim: "\(recordCount)")
                .font(.caption.monospacedDigit())
                .foregroundColor(Color(.secondaryLabel))
        }
        .textCase(nil)
        .accessibilityElement(children: .combine)
    }
}

struct ReplayRecordFilterMenu: View {
    @Binding var selectedFilter: ReplayRecordFilter
    let recordCount: (ReplayRecordFilter) -> Int

    var body: some View {
        Menu {
            Picker(selection: $selectedFilter) {
                ForEach(ReplayRecordFilter.allCases, id: \.self) { filter in
                    Text(verbatim: "\(filter.title) (\(recordCount(filter)))").tag(filter)
                }
            } label: {
                EmptyView()
            }
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: "\(selectedFilter.title) · \(recordCount(selectedFilter))")
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
            }
            .font(.footnote.weight(.medium))
        }
        .textCase(nil)
    }
}

private struct ReplayRecordStateSymbol: View {
    let state: ReplayRecordState

    var body: some View {
        Image(systemName: state.symbolName)
            .font(.subheadline)
            .foregroundStyle(state.tint)
            .frame(width: 18)
            .accessibilityLabel(state.accessibilityLabel)
    }
}

private struct ReplayModifiedTag: View {
    var body: some View {
        Label {
            Text(verbatim: "Modified")
        } icon: {
            Image(systemName: "pencil.circle.fill")
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(Color.indigo)
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(Color.indigo.opacity(0.14), in: Capsule())
        .labelStyle(ReplayCompactTagLabelStyle())
        .accessibilityLabel(verbatim: "Response modified")
    }
}

private struct ReplayCompactTagLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon
            configuration.title
        }
    }
}

private struct ReplayRecordStateTag: View {
    let state: ReplayRecordState

    var body: some View {
        Text(verbatim: title)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(state.tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(state.tint.opacity(0.12), in: Capsule())
            .accessibilityHidden(true)
    }

    private var title: String {
        switch state {
        case .served(let count, let latestMissedLiveInteractionID):
            let servedTitle = count == 1 ? "Served" : "Served \(count)\u{00D7}"
            return latestMissedLiveInteractionID == nil ? servedTitle : servedTitle + " · then not matched"
        case .missed: return "Not matched"
        case .waiting: return "Not requested yet"
        case .unavailable: return "Can't be replayed"
        }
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
