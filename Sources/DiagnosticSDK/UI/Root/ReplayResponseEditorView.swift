import SwiftUI

struct ReplayResponseEditorView: View {
    @StateObject private var viewModel: ReplayResponseEditorViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var isAskingToSaveChanges = false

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
            .environment(\.defaultMinListRowHeight, 0)
            .navigationBarTitle(verbatim: "Edit Response", displayMode: .inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: cancel) {
                        Text(verbatim: "Cancel")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: saveAfterEndingEditing) {
                        Text(verbatim: "Save").fontWeight(.semibold)
                    }
                }
            }
            .alert(Text(verbatim: "Save your changes?"), isPresented: $isAskingToSaveChanges) {
                Button(action: saveAfterEndingEditing) {
                    Text(verbatim: "Save")
                }
                Button(role: .destructive, action: { dismiss() }) {
                    Text(verbatim: "Discard Changes")
                }
                Button(role: .cancel, action: {}) {
                    Text(verbatim: "Keep Editing")
                }
            } message: {
                Text(verbatim: "Your edits to this response are not saved yet.")
            }
            .background(SheetDismissAttemptObserver(onDismissAttempt: askToSaveChanges))
        }
        .interactiveDismissDisabled(viewModel.hasUnsavedChanges)
    }

    private func cancel() {
        if viewModel.hasUnsavedChanges {
            askToSaveChanges()
        } else {
            dismiss()
        }
    }

    private func askToSaveChanges() {
        isAskingToSaveChanges = true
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
                    .foregroundColor(statusTint)
                    .frame(maxWidth: 80)
                Text(verbatim: ReplayResponseEditorViewModel.statusTitle(of: viewModel.statusCode))
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(statusTint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(statusTint.opacity(0.12), in: Capsule())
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

    private var statusTint: Color {
        HTTPStatusCodeStyle.tint(of: viewModel.statusCode)
    }

    private var headersSection: some View {
        Section {
            treeRows(in: .headers)
        } header: {
            Text(verbatim: "Headers")
        }
    }

    private var bodySection: some View {
        Section {
            switch viewModel.bodyContent {
            case .structured:
                treeRows(in: .body)
            case .text(let text):
                ReplayReadOnlyBodyText(text: text)
            case .none:
                Text(verbatim: "No body")
                    .foregroundStyle(.secondary)
            case .binary:
                Text(verbatim: "Binary bodies can't be edited")
                    .foregroundStyle(.secondary)
            }
        } header: {
            HStack(spacing: 8) {
                Text(verbatim: "Body")
                if let formatTitle {
                    Text(verbatim: formatTitle)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color(.tertiarySystemFill), in: Capsule())
                }
                Spacer()
                bodyActionsMenu
            }
        } footer: {
            Text(verbatim: "Tap a value to edit it, then tap \u{2713} to confirm. Touch and hold a line for more actions.")
        }
    }

    private var formatTitle: String? {
        guard case .structured(let format) = viewModel.bodyContent else { return nil }
        switch format {
        case .json: return "JSON"
        case .formURLEncoded: return "Form"
        case .xml: return "XML"
        }
    }

    private func treeRows(in scope: ReplayEditableTreeScope) -> some View {
        let tree = viewModel.tree(in: scope)
        let actions = viewModel.rowActions(in: scope)
        return ForEach(tree.rows) { row in
            ReplayJSONEditableRow(
                row: row,
                isModified: tree.isModified(row),
                allowsTypeChanges: tree.allowsTypeChanges,
                editingTarget: tree.editingTarget,
                actions: actions
            )
            .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
            .listRowSeparator(.hidden)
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
        isModified ? Color.accentColor.opacity(0.08) : Color(.secondarySystemGroupedBackground)
    }
}

struct ReplayJSONRowActions {
    let onTap: (DiagnosticJSONTreeRow) -> Void
    let onBeginEditingValue: (DiagnosticJSONPath) -> Void
    let onBeginRenamingKey: (DiagnosticJSONPath) -> Void
    let onCancelEditing: () -> Void
    let onCommitValueText: (String, DiagnosticJSONPath) -> Void
    let onCommitKey: (String, DiagnosticJSONPath) -> Void
    let onReplaceValue: (DiagnosticJSONValue, DiagnosticJSONPath) -> Void
    let onAddMember: (DiagnosticJSONPath) -> Void
    let onAppendElement: (DiagnosticJSONPath) -> Void
    let onRemove: (DiagnosticJSONPath) -> Void
}

private struct ReplayJSONEditableRow: View {
    let row: DiagnosticJSONTreeRow
    let isModified: Bool
    let allowsTypeChanges: Bool
    let editingTarget: ReplayJSONEditingTarget?
    let actions: ReplayJSONRowActions

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Capsule()
                .fill(isModified ? Color.accentColor : Color.clear)
                .frame(width: 3)
                .padding(.vertical, 4)
                .padding(.trailing, 5)
            DiagnosticJSONDepthGuides(depth: row.depth)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                DiagnosticJSONDisclosureIndicator(row: row)
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 6)
        }
        .fixedSize(horizontal: false, vertical: true)
        .contentShape(Rectangle())
        .onTapGesture {
            guard editingTarget == nil else { return }
            withAnimation(.easeInOut(duration: 0.15)) { actions.onTap(row) }
        }
        .contextMenu { rowMenu }
    }

    @ViewBuilder
    private var content: some View {
        switch editingTarget {
        case .value(row.path):
            VStack(alignment: .leading, spacing: 4) {
                Text(DiagnosticJSONTreeRowText.attributedLabel(of: row))
                ReplayJSONInlineTextField(
                    initialText: row.value.editableText ?? "",
                    tokenKind: tokenKind,
                    keyboardType: valueKeyboardType,
                    onCommit: { actions.onCommitValueText($0, row.path) },
                    onCancel: actions.onCancelEditing
                )
            }
        case .key(row.path):
            if case .key(let key) = row.label {
                ReplayJSONInlineTextField(
                    initialText: key,
                    tokenKind: .key,
                    keyboardType: .default,
                    onCommit: { actions.onCommitKey($0, row.path) },
                    onCancel: actions.onCancelEditing
                )
            }
        default:
            Text(DiagnosticJSONTreeRowText.attributedText(of: row))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var valueKeyboardType: UIKeyboardType {
        if case .number = row.value { return .numbersAndPunctuation }
        return .default
    }

    private var tokenKind: DiagnosticJSONTokenKind {
        DiagnosticJSONPrinter.scalarToken(of: row.value)?.kind ?? .literal
    }

    @ViewBuilder
    private var rowMenu: some View {
        if row.value.editableText != nil {
            Button(action: { actions.onBeginEditingValue(row.path) }) {
                Label(verbatim: "Edit Value", systemImage: "pencil")
            }
        }
        if case .key = row.label {
            Button(action: { actions.onBeginRenamingKey(row.path) }) {
                Label(verbatim: "Rename Key", systemImage: "character.cursor.ibeam")
            }
        }
        if case .object = row.value {
            Button(action: { actions.onAddMember(row.path) }) {
                Label(verbatim: "Add Field", systemImage: "plus")
            }
        }
        if case .array = row.value {
            Button(action: { actions.onAppendElement(row.path) }) {
                Label(verbatim: "Add Item", systemImage: "plus")
            }
        }
        if allowsTypeChanges {
            changeTypeMenu
        }
        if row.label != .root {
            Button(role: .destructive, action: { actions.onRemove(row.path) }) {
                Label(verbatim: "Remove", systemImage: "trash")
            }
        }
    }

    private var changeTypeMenu: some View {
        Menu {
            Button(action: { actions.onReplaceValue(.string(""), row.path) }) { Text(verbatim: "Text") }
            Button(action: { actions.onReplaceValue(.number("0"), row.path) }) { Text(verbatim: "Number") }
            Button(action: { actions.onReplaceValue(.bool(true), row.path) }) { Text(verbatim: "Boolean") }
            Button(action: { actions.onReplaceValue(.null, row.path) }) { Text(verbatim: "null") }
            Button(action: { actions.onReplaceValue(.object([]), row.path) }) { Text(verbatim: "Empty Object") }
            Button(action: { actions.onReplaceValue(.array([]), row.path) }) { Text(verbatim: "Empty List") }
        } label: {
            Label(verbatim: "Change Type", systemImage: "arrow.triangle.swap")
        }
    }
}

private struct ReplayJSONInlineTextField: View {
    let initialText: String
    let tokenKind: DiagnosticJSONTokenKind
    let keyboardType: UIKeyboardType
    let onCommit: (String) -> Void
    let onCancel: () -> Void

    @State private var draftText = ""
    @State private var hasFinished = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            field
                .font(DiagnosticJSONTheme.font(for: tokenKind))
                .foregroundColor(DiagnosticJSONTheme.color(for: tokenKind))
                .keyboardType(keyboardType)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .focused($isFocused)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .onSubmit(commit)
            Button(action: cancel) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Color(.systemGray3))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(verbatim: "Cancel change")
            Button(action: commit) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(verbatim: "Confirm change")
        }
        .onAppear {
            draftText = initialText
            isFocused = true
        }
        .onChange(of: isFocused) { isFocused in
            if !isFocused { commit() }
        }
    }

    @ViewBuilder
    private var field: some View {
        if #available(iOS 16.0, *) {
            TextField(String(""), text: $draftText, axis: .vertical)
        } else {
            TextField(String(""), text: $draftText)
        }
    }

    private func commit() {
        guard !hasFinished else { return }
        hasFinished = true
        onCommit(draftText)
    }

    private func cancel() {
        guard !hasFinished else { return }
        hasFinished = true
        onCancel()
    }
}

private struct ReplayReadOnlyBodyText: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: text)
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: "Only JSON, form and XML bodies can be edited.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

private struct SheetDismissAttemptObserver: UIViewControllerRepresentable {
    let onDismissAttempt: () -> Void

    func makeUIViewController(context: Context) -> SheetDismissAttemptObserverController {
        SheetDismissAttemptObserverController()
    }

    func updateUIViewController(_ controller: SheetDismissAttemptObserverController, context: Context) {
        controller.delegateProxy.onDismissAttempt = onDismissAttempt
        controller.restoreDelegateProxyIfReplaced()
    }
}

private final class SheetDismissAttemptObserverController: UIViewController {
    let delegateProxy = SheetDismissAttemptDelegateProxy()
    private weak var observedPresentationController: UIPresentationController?

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if observedPresentationController == nil {
            observedPresentationController = topmostPresentedController?.presentationController
        }
        restoreDelegateProxyIfReplaced()
    }

    func restoreDelegateProxyIfReplaced() {
        guard let observedPresentationController, observedPresentationController.delegate !== delegateProxy else { return }
        delegateProxy.originalDelegate = observedPresentationController.delegate
        observedPresentationController.delegate = delegateProxy
    }

    private var topmostPresentedController: UIViewController? {
        var controller = view.window?.rootViewController
        while let presentedController = controller?.presentedViewController, !presentedController.isBeingDismissed {
            controller = presentedController
        }
        return controller
    }
}

private final class SheetDismissAttemptDelegateProxy: NSObject, UIAdaptivePresentationControllerDelegate {
    weak var originalDelegate: UIAdaptivePresentationControllerDelegate?
    var onDismissAttempt: () -> Void = {}

    func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
        originalDelegate?.presentationControllerDidAttemptToDismiss?(presentationController)
        onDismissAttempt()
    }

    override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || originalDelegate?.responds(to: selector) == true
    }

    override func forwardingTarget(for selector: Selector!) -> Any? {
        originalDelegate
    }
}
