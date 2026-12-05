import SwiftUI

struct ReplayResponseEditorView: View {
    @StateObject private var viewModel: ReplayResponseEditorViewModel
    @State private var isShowingHeaders = false
    @Environment(\.dismiss) private var dismiss

    init(target: ReplayResponseEditorTarget) {
        _viewModel = StateObject(wrappedValue: ReplayResponseEditorViewModel(target: target))
    }

    var body: some View {
        NavigationView {
            Form {
                Section {
                    Picker(selection: $viewModel.mode) {
                        Text(verbatim: "Response").tag(ReplayResponseEditorMode.response)
                        Text(verbatim: "Network error").tag(ReplayResponseEditorMode.networkFailure)
                    } label: {
                        EmptyView()
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                } footer: {
                    Text(verbatim: viewModel.endpointTitle)
                        .font(.caption.monospaced())
                }

                switch viewModel.mode {
                case .response:
                    statusSection
                    headersSection
                    bodySection
                case .networkFailure:
                    networkFailureSection
                }

                if viewModel.wasModifiedBeforeEditing {
                    Section {
                        Button(role: .destructive) {
                            viewModel.restoreOriginal()
                            dismiss()
                        } label: {
                            Label(verbatim: "Restore Original Response", systemImage: "arrow.uturn.backward")
                        }
                    }
                }
            }
            .navigationBarTitle(verbatim: "Edit Response", displayMode: .inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: { dismiss() }) {
                        Text(verbatim: "Cancel")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: saveAfterEndingEditing) {
                        Text(verbatim: "Save").fontWeight(.semibold)
                    }
                }
            }
        }
    }

    private func saveAfterEndingEditing() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        DispatchQueue.main.async {
            viewModel.save()
            dismiss()
        }
    }

    private var statusSection: some View {
        Section {
            HStack(spacing: 12) {
                TextField(String("200"), value: $viewModel.statusCode, format: .number)
                    .keyboardType(.numberPad)
                    .font(.body.monospacedDigit().weight(.semibold))
                    .frame(maxWidth: 80)
                Text(verbatim: ReplayResponseEditorViewModel.statusTitle(of: viewModel.statusCode))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Menu {
                    ForEach(ReplayResponseEditorViewModel.commonStatusCodes, id: \.self) { statusCode in
                        Button(action: { viewModel.statusCode = statusCode }) {
                            Text(verbatim: "\(statusCode) \(ReplayResponseEditorViewModel.statusTitle(of: statusCode))")
                        }
                    }
                } label: {
                    Image(systemName: "list.bullet.circle")
                        .font(.title3)
                }
                .accessibilityLabel(verbatim: "Common status codes")
            }
            .listRowBackground(ReplayEditorModificationStyle.background(isModified: viewModel.isStatusCodeModified))
        } header: {
            Text(verbatim: "Status")
        }
    }

    private var headersSection: some View {
        Section {
            Button(action: { withAnimation(.easeInOut(duration: 0.2)) { isShowingHeaders.toggle() } }) {
                HStack {
                    Text(verbatim: viewModel.headers.count == 1 ? "1 header" : "\(viewModel.headers.count) headers")
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: isShowingHeaders ? "chevron.up" : "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            if isShowingHeaders {
                headerRows
            }
        } header: {
            Text(verbatim: "Headers")
        }
    }

    @ViewBuilder
    private var headerRows: some View {
        ForEach($viewModel.headers) { $header in
            VStack(alignment: .leading, spacing: 4) {
                TextField(String("Name"), text: $header.name)
                    .font(.caption.monospaced().weight(.semibold))
                    .foregroundColor(DiagnosticJSONTheme.color(for: .key))
                TextField(String("Value"), text: $header.value)
                    .font(.caption.monospaced())
            }
            .textInputAutocapitalization(.never)
            .disableAutocorrection(true)
        }
        .onDelete(perform: viewModel.removeHeaders(at:))
        Button(action: viewModel.addHeader) {
            Label(verbatim: "Add Header", systemImage: "plus.circle")
        }
    }

    private var bodySection: some View {
        Section {
            switch viewModel.body {
            case .json:
                ForEach(viewModel.jsonRows) { row in
                    ReplayJSONEditorRow(
                        row: row,
                        isModified: viewModel.isModified(row),
                        onToggleExpansion: { viewModel.toggleExpansion(of: row.path) },
                        onChange: { viewModel.setJSONValue($0, at: row.path) },
                        onRemove: { viewModel.removeJSONValue(at: row.path) }
                    )
                }
            case .text(let text):
                ReplayBodyTextEditor(text: text, onCommit: viewModel.setBodyText)
            case .none:
                Text(verbatim: "No body")
                    .foregroundStyle(.secondary)
            case .binary:
                Text(verbatim: "Binary bodies can't be edited")
                    .foregroundStyle(.secondary)
            }
        } header: {
            HStack {
                Text(verbatim: "Body")
                Spacer()
                bodyActionsMenu
            }
        }
    }

    private var bodyActionsMenu: some View {
        Menu {
            Button(action: viewModel.replaceBodyWithEmptyJSONObject) {
                Label(verbatim: "Empty JSON Object", systemImage: "curlybraces")
            }
            Button(action: viewModel.replaceBodyWithInvalidJSON) {
                Label(verbatim: "Invalid JSON", systemImage: "exclamationmark.triangle")
            }
            Button(role: .destructive, action: viewModel.removeBody) {
                Label(verbatim: "No Body", systemImage: "xmark.circle")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.body)
        }
        .textCase(nil)
        .accessibilityLabel(verbatim: "Body actions")
    }

    private var networkFailureSection: some View {
        Section {
            ForEach(ReplaySimulatedNetworkFailure.allCases) { networkFailure in
                Button(action: { viewModel.simulatedNetworkFailure = networkFailure }) {
                    HStack(spacing: 12) {
                        Image(systemName: networkFailure.symbolName)
                            .frame(width: 24)
                            .foregroundStyle(.orange)
                        Text(verbatim: networkFailure.title)
                            .foregroundStyle(.primary)
                        Spacer()
                        if viewModel.simulatedNetworkFailure == networkFailure {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.tint)
                        }
                    }
                }
            }
        } footer: {
            Text(verbatim: "The app receives this error instead of a response, after the recorded duration.")
        }
    }
}

private enum ReplayEditorModificationStyle {
    static func background(isModified: Bool) -> Color {
        isModified ? Color.orange.opacity(0.14) : Color(.secondarySystemGroupedBackground)
    }
}

private struct ReplayJSONEditorRow: View {
    let row: DiagnosticJSONTreeRow
    let isModified: Bool
    let onToggleExpansion: () -> Void
    let onChange: (DiagnosticJSONValue) -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Color.clear
                .frame(width: DiagnosticJSONTheme.indentation(forDepth: row.depth), height: 1)
            expansionControl
            label
            valueEditor
            Spacer(minLength: 0)
            actionsMenu
        }
        .listRowBackground(ReplayEditorModificationStyle.background(isModified: isModified))
    }

    @ViewBuilder
    private var expansionControl: some View {
        if row.isExpandable {
            Button(action: onToggleExpansion) {
                Image(systemName: row.isExpanded ? "chevron.down" : "chevron.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 14)
            }
            .buttonStyle(.borderless)
        } else {
            Color.clear.frame(width: 14, height: 1)
        }
    }

    @ViewBuilder
    private var label: some View {
        switch row.label {
        case .root:
            EmptyView()
        case .key(let key):
            Text(verbatim: "\(key):")
                .font(DiagnosticJSONTheme.font(for: .key))
                .foregroundColor(DiagnosticJSONTheme.color(for: .key))
                .lineLimit(1)
        case .index(let index):
            Text(verbatim: "[\(index)]")
                .font(DiagnosticJSONTheme.font(for: .punctuation))
                .foregroundColor(DiagnosticJSONTheme.color(for: .punctuation))
        }
    }

    @ViewBuilder
    private var valueEditor: some View {
        switch row.value {
        case .object(let members):
            containerSummary("{\(members.count)}")
        case .array(let elements):
            containerSummary("[\(elements.count)]")
        case .string(let text):
            ReplayJSONScalarField(
                committedText: text,
                tokenKind: .string,
                keyboardType: .default,
                onCommit: { onChange(.string($0)) }
            )
        case .number(let number):
            ReplayJSONScalarField(
                committedText: number,
                tokenKind: .number,
                keyboardType: .numbersAndPunctuation,
                onCommit: { newNumber in
                    guard Double(newNumber) != nil else { return }
                    onChange(.number(newNumber))
                }
            )
        case .bool(let flag):
            Toggle(isOn: Binding(get: { flag }, set: { onChange(.bool($0)) })) {
                Text(verbatim: flag ? "true" : "false")
                    .font(DiagnosticJSONTheme.font(for: .literal))
                    .foregroundColor(DiagnosticJSONTheme.color(for: .literal))
            }
            .tint(DiagnosticJSONTheme.color(for: .literal))
            .fixedSize()
        case .null:
            Text(verbatim: "null")
                .font(DiagnosticJSONTheme.font(for: .literal))
                .foregroundColor(DiagnosticJSONTheme.color(for: .literal))
        }
    }

    private func containerSummary(_ summary: String) -> some View {
        Text(verbatim: summary)
            .font(DiagnosticJSONTheme.font(for: .punctuation))
            .foregroundColor(DiagnosticJSONTheme.color(for: .punctuation))
    }

    private var actionsMenu: some View {
        Menu {
            Button(action: { onChange(.string("")) }) {
                Label(verbatim: "Change to Text", systemImage: "textformat")
            }
            Button(action: { onChange(.number("0")) }) {
                Label(verbatim: "Change to Number", systemImage: "number")
            }
            Button(action: { onChange(.bool(true)) }) {
                Label(verbatim: "Change to Boolean", systemImage: "switch.2")
            }
            Button(action: { onChange(.null) }) {
                Label(verbatim: "Set to null", systemImage: "circle.slash")
            }
            if case .array = row.value {
                Button(action: { onChange(.array([])) }) {
                    Label(verbatim: "Empty the List", systemImage: "square.dashed")
                }
            }
            if case .object = row.value {
                Button(action: { onChange(.object([])) }) {
                    Label(verbatim: "Empty the Object", systemImage: "square.dashed")
                }
            }
            if row.label != .root {
                Button(role: .destructive, action: onRemove) {
                    Label(verbatim: "Remove", systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 24)
        }
        .accessibilityLabel(verbatim: "Field actions")
    }
}

private struct ReplayJSONScalarField: View {
    let committedText: String
    let tokenKind: DiagnosticJSONTokenKind
    let keyboardType: UIKeyboardType
    let onCommit: (String) -> Void

    @State private var draftText = ""

    var body: some View {
        TextField(String(""), text: $draftText, onEditingChanged: { isEditing in
            if !isEditing { commit() }
        })
        .onSubmit(commit)
        .font(DiagnosticJSONTheme.font(for: tokenKind))
        .foregroundColor(DiagnosticJSONTheme.color(for: tokenKind))
        .keyboardType(keyboardType)
        .textInputAutocapitalization(.never)
        .disableAutocorrection(true)
        .onAppear { draftText = committedText }
        .onChange(of: committedText) { draftText = $0 }
    }

    private func commit() {
        guard draftText != committedText else { return }
        onCommit(draftText)
    }
}

private struct ReplayBodyTextEditor: View {
    let text: String
    let onCommit: (String) -> Void

    @State private var draftText = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextEditor(text: $draftText)
            .font(.caption.monospaced())
            .frame(minHeight: 160)
            .focused($isFocused)
            .textInputAutocapitalization(.never)
            .disableAutocorrection(true)
            .onAppear { draftText = text }
            .onChange(of: text) { draftText = $0 }
            .onChange(of: isFocused) { isFocused in
                if !isFocused, draftText != text { onCommit(draftText) }
            }
    }
}
