import SwiftUI
import Foundation
import UIKit

struct NetworkInteractionDetailView: View {
    /// Same thresholds as response body for plain text: request/response headers and bodies.
    private static let plainTextFullViewCharacterThreshold = 900
    private static let plainTextPreviewLineLimit = 10
    
    private let interactionId: String
    private let comparisonOrigin: ComparedInteractionOrigin
    @ObservedObject private var comparisonSelection = InteractionComparisonSelection.shared
    @Environment(\.interactionComparisonPresenter) private var presentComparison
    
    @StateObject private var viewModel: NetworkInteractionDetailViewModel
    @State private var selectedDecodedToken: DecodedTokenItem?
    @State private var isCopiedToastVisible = false
    
    init(interactionId: String, store: DiagnosticSessionStore = .shared) {
        self.interactionId = interactionId
        self.comparisonOrigin = .live
        _viewModel = StateObject(wrappedValue: NetworkInteractionDetailViewModel(interactionId: interactionId, store: store))
    }
    
    /// Static detail for an archived trace (no live store subscription).
    init(archivedInteraction: NetworkInteraction, comparisonOrigin: ComparedInteractionOrigin) {
        self.interactionId = archivedInteraction.id
        self.comparisonOrigin = comparisonOrigin
        _viewModel = StateObject(wrappedValue: NetworkInteractionDetailViewModel(archivedInteraction: archivedInteraction))
    }
    
    var body: some View {
        Form {
            if let interaction = viewModel.interaction {
                switch viewModel.selectedTab {
                case .summary:
                    overviewSection(interaction)
                case .request:
                    requestSection(content: viewModel.content)
                case .response:
                    responseSection(
                        responseAvailability: viewModel.responseAvailability(of: interaction),
                        content: viewModel.content
                    )
                case .timing:
                    timingSection(content: viewModel.content)
                }
            } else {
                Section(verbatim: "Interaction") {
                    Text(verbatim: "Unable to load details for this request.")
                        .foregroundColor(.secondary)
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if viewModel.interaction != nil {
                tabPicker
            }
        }
        .navigationBarTitle(verbatim: "Request Detail", displayMode: .inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if let interaction = viewModel.interaction {
                    actionsMenu(for: interaction)
                }
            }
        }
        .overlay(alignment: .top) {
            if isCopiedToastVisible {
                CopiedToastView()
                    .padding(.top, 56)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.78), value: isCopiedToastVisible)
        .onAppear {
            viewModel.start()
        }
        .presentsDiagnosticFullScreenContent()
        .sheet(item: $selectedDecodedToken) { token in
            DecodedTokenPreviewSheet(token: token)
        }
        .sheet(item: $viewModel.shareItem) { item in
            DiagnosticActivityView(activityItems: [item.url])
        }
        .alert(
            Text(verbatim: "Share failed"),
            isPresented: Binding(
                get: { viewModel.shareErrorMessage != nil },
                set: { if !$0 { viewModel.shareErrorMessage = nil } }
            ),
            actions: {
                Button(verbatim: "OK", role: .cancel) {
                    viewModel.shareErrorMessage = nil
                }
            },
            message: {
                Text(viewModel.shareErrorMessage ?? "")
            }
        )
    }
    
    private var tabPicker: some View {
        Picker(verbatim: "Section", selection: $viewModel.selectedTab) {
            ForEach(NetworkInteractionDetailTab.allCases) { tab in
                Text(tab.rawValue).tag(tab)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }
    
    private func actionsMenu(for interaction: NetworkInteraction) -> some View {
        Menu {
            if let curlCommand = viewModel.curlCommand {
                Button {
                    copyToPasteboard(curlCommand)
                } label: {
                    Label(verbatim: "Copy as cURL", systemImage: "terminal")
                }
            }
            Button {
                copyToPasteboard(interaction.request.url)
            } label: {
                Label(verbatim: "Copy URL", systemImage: "link")
            }
            Button {
                viewModel.copyableResponseBody.map(copyToPasteboard)
            } label: {
                Label(verbatim: "Copy Response Body", systemImage: "doc.on.doc")
            }
            .disabled(viewModel.copyableResponseBody == nil)
            Divider()
            InteractionComparisonMenuItems(
                reference: comparableReference(of: interaction),
                isSelected: comparisonSelection.isSelected(comparedInteractionID: comparisonOrigin.comparedInteractionID(ofInteractionID: interaction.id)),
                hasSelection: comparisonSelection.selectedInteraction != nil,
                presentComparison: presentComparison
            )
            Divider()
            Button(action: viewModel.shareRequestReport) {
                Label(verbatim: "Share Request", systemImage: "square.and.arrow.up")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel(verbatim: "Request actions")
    }
    
    private func comparableReference(of interaction: NetworkInteraction) -> ComparableInteractionReference {
        ComparableInteractionReference(
            interactionID: interaction.id,
            origin: comparisonOrigin,
            payload: { interaction }
        )
    }

    private func copyToPasteboard(_ text: String) {
        UIPasteboard.general.string = text
        isCopiedToastVisible = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            isCopiedToastVisible = false
        }
    }
    
    private func overviewSection(_ interaction: NetworkInteraction) -> some View {
        Section {
            NetworkInteractionSummaryHeader(
                method: interaction.request.method,
                responseAvailability: viewModel.responseAvailability(of: interaction),
                status: interaction.response?.status,
                statusReasonPhrase: viewModel.statusReasonPhrase(of: interaction),
                durationMs: interaction.durationMs,
                responseSize: viewModel.displayedResponseSize(of: interaction)
            )
            urlOverviewRow(urlString: interaction.request.url)
            detailRow(
                title: "Screen",
                value: interaction.screenName ?? "Background",
                titleStyle: .overview,
                valueStyle: .overview
            )
            detailRow(
                title: "Timestamp",
                value: interaction.startedAt.formatted(date: .abbreviated, time: .standard),
                titleStyle: .overview,
                valueStyle: .overview
            )
        }
    }
    
    private func urlOverviewRow(urlString: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let requestURLParts = viewModel.requestURLParts {
                RequestURLBlock(parts: requestURLParts, onCopy: copyToPasteboard)
            } else {
                DiagnosticContentHeader(title: "URL", copiedText: urlString)
                DiagnosticReadableTextBlock(
                    text: urlString,
                    kind: .url,
                    sheetTitle: "URL",
                    maxCharactersBeforeFull: 500,
                    previewLineLimit: 8
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }
    
    private func timingSection(content: NetworkInteractionDetailContent?) -> some View {
        Section {
            if let content {
                if content.timingRows.isEmpty {
                    Text(verbatim: "No timing captured.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(content.timingRows) { row in
                        detailRow(title: row.title, value: row.value, titleStyle: .overview, valueStyle: .overview)
                    }
                }
            } else {
                contentFormattingRow
            }
        }
    }
    
    private func requestSection(content: NetworkInteractionDetailContent?) -> some View {
        Section {
            if let content {
                headersBlock(title: "Headers", headers: content.requestHeaders)
                bodyBlock(title: "Body", formattedBody: content.requestBody, notice: content.requestBodyNotice)
                tokenDecoderBlock(title: "Token Decoder", decodedTokens: content.requestTokens)
            } else {
                contentFormattingRow
            }
        }
    }
    
    private func responseSection(
        responseAvailability: ResponseAvailability,
        content: NetworkInteractionDetailContent?
    ) -> some View {
        Section {
            switch responseAvailability {
            case .received:
                if let content {
                    headersBlock(title: "Headers", headers: content.responseHeaders)
                    bodyBlock(title: "Body", formattedBody: content.responseBody, notice: content.responseBodyNotice)
                    tokenDecoderBlock(title: "Token Decoder", decodedTokens: content.responseTokens)
                    errorBlock(content.responseError)
                } else {
                    contentFormattingRow
                }
            case .awaiting:
                progressRow(message: "Waiting for response…")
            case .neverReceived:
                Text(verbatim: "No response received before the session ended.")
                    .foregroundColor(.secondary)
            }
        }
    }
    
    @ViewBuilder
    private func errorBlock(_ responseError: FormattedHTTPBody) -> some View {
        switch responseError {
        case .empty:
            detailRow(title: "Error", value: "None", titleStyle: .sectionLabel, valueStyle: .standard)
        case .json(let document):
            errorContainer(copiedText: document.prettyJSON) {
                DiagnosticJSONPreviewBlock(document: document, sheetTitle: "Error")
            }
        case .plain(let errorText), .notCaptured(let errorText):
            errorContainer(copiedText: errorText) {
                DiagnosticReadableTextBlock(
                    text: errorText,
                    kind: .plain,
                    sheetTitle: "Error",
                    maxCharactersBeforeFull: Self.plainTextFullViewCharacterThreshold,
                    previewLineLimit: Self.plainTextPreviewLineLimit
                )
            }
        }
    }
    
    private func errorContainer<Content: View>(copiedText: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            DiagnosticContentHeader(title: "Error", copiedText: copiedText)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }
    
    private var contentFormattingRow: some View {
        progressRow(message: "Formatting…")
    }

    private func progressRow(message: String) -> some View {
        HStack(spacing: 10) {
            ProgressView()
            Text(message)
                .font(.footnote)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
    }
    
    private enum DetailLabelFontStyle {
        case standard
        case overview
        case sectionLabel
    }
    
    private func detailRow(
        title: String,
        value: String,
        multiline: Bool = false,
        titleStyle: DetailLabelFontStyle = .standard,
        valueStyle: DetailLabelFontStyle = .standard
    ) -> some View {
        let titleFont: Font
        let valueFont: Font
        let titleWidth: CGFloat
        switch (titleStyle, valueStyle) {
        case (.overview, .overview):
            titleFont = .subheadline.weight(.semibold)
            valueFont = multiline ? .callout.monospaced() : .callout.weight(.medium)
            titleWidth = 100
        case (.sectionLabel, .standard):
            titleFont = .subheadline.weight(.semibold)
            valueFont = multiline ? .body.monospaced() : .body.weight(.medium)
            titleWidth = 100
        default:
            titleFont = .caption.weight(.semibold)
            valueFont = multiline ? .body.monospaced() : .body.weight(.medium)
            titleWidth = 90
        }
        return HStack(alignment: .top, spacing: 10) {
            Text(title)
                .font(titleFont)
                .foregroundColor(.secondary)
                .frame(width: titleWidth, alignment: .leading)
            
            Text(value)
                .font(valueFont)
                .foregroundColor(.primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: multiline)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
    }

    private func tokenDecoderBlock(title: String, decodedTokens: [DecodedTokenItem]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)

            if decodedTokens.isEmpty {
                Text(verbatim: "No decodable JWT token found.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } else {
                Text(verbatim: "Detected tokens: \(decodedTokens.count)")
                    .font(.footnote)
                    .foregroundColor(.secondary)

                ForEach(decodedTokens) { token in
                    Button {
                        selectedDecodedToken = token
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(token.source)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundColor(.primary)
                                    .lineLimit(2)
                                Text(token.rawToken)
                                    .font(.caption.monospaced())
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.vertical, 4)
    }
    
    private func headersBlock(title: String, headers: FormattedHTTPHeaders) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            DiagnosticContentHeader(title: title, copiedText: headers.copyableText)
            
            switch headers {
            case .empty:
                Text(verbatim: "No headers")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            case .json(let document):
                DiagnosticJSONPreviewBlock(document: document, sheetTitle: title)
            case .unavailable:
                Text(verbatim: "Unable to display headers")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
    
    private func bodyBlock(title: String, formattedBody: FormattedHTTPBody, notice: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            DiagnosticContentHeader(title: title, copiedText: formattedBody.copyableText)
            
            if let notice {
                Label(notice, systemImage: "scissors")
                    .font(.footnote)
                    .foregroundColor(.orange)
            }
            
            switch formattedBody {
            case .empty:
                Text(verbatim: "No body")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            case .json(let document):
                DiagnosticJSONPreviewBlock(document: document, sheetTitle: title)
            case .plain(let text):
                DiagnosticReadableTextBlock(
                    text: text,
                    kind: .plain,
                    sheetTitle: title,
                    maxCharactersBeforeFull: Self.plainTextFullViewCharacterThreshold,
                    previewLineLimit: Self.plainTextPreviewLineLimit
                )
            case .notCaptured(let message):
                Text(message)
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

private struct DecodedTokenPreviewSheet: View {
    let token: DecodedTokenItem
    @Environment(\.presentationMode) private var presentationMode

    var body: some View {
        NavigationView {
            Form {
                Section {
                    DiagnosticReadableTextBlock(
                        text: token.rawToken,
                        kind: .plain,
                        sheetTitle: "\(token.source) Token",
                        maxCharactersBeforeFull: 280,
                        previewLineLimit: 2
                    )
                } header: {
                    DiagnosticContentHeader(title: "Detected Value", copiedText: token.rawToken)
                        .textCase(nil)
                }

                Section {
                    if let decodedTokenDocument = DiagnosticJSONDocument(jsonText: token.decodedJSON) {
                        DiagnosticJSONPreviewBlock(document: decodedTokenDocument, sheetTitle: "\(token.source) Decoded Token")
                    } else {
                        DiagnosticReadableTextBlock(text: token.decodedJSON, sheetTitle: "\(token.source) Decoded Token")
                    }
                } header: {
                    DiagnosticContentHeader(title: "Decoded Token", copiedText: token.decodedJSON)
                        .textCase(nil)
                }
            }
            .navigationBarTitle(token.source, displayMode: .inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(verbatim: "Done") {
                        presentationMode.wrappedValue.dismiss()
                    }
                }
            }
            .presentsDiagnosticFullScreenContent()
        }
    }
}

private struct NetworkInteractionSummaryHeader: View {
    let method: String
    let responseAvailability: ResponseAvailability
    let status: Int?
    let statusReasonPhrase: String?
    let durationMs: Int?
    let responseSize: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ReplayMethodBadge(method: method)
                statusView
                Spacer(minLength: 0)
            }
            HStack(spacing: 16) {
                durationLabel
                Label(verbatim: responseSize, systemImage: "arrow.down.circle")
                    .foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
            .font(.subheadline.weight(.medium))
            .monospacedDigit()
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var statusView: some View {
        switch responseAvailability {
        case .received:
            TraceStatusPill(status: status)
            if let statusReasonPhrase {
                Text(verbatim: statusReasonPhrase)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
        case .awaiting:
            ProgressView()
                .controlSize(.small)
            Text(verbatim: "Waiting for response")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        case .neverReceived:
            Text(verbatim: "No response")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var durationLabel: some View {
        if let durationMs {
            let durationSeverity = TraceDurationSeverity(durationMs: durationMs)
            Label(verbatim: TraceDurationFormatting.formattedDuration(durationMs), systemImage: "timer")
                .foregroundStyle(durationSeverity.tint)
                .font(.subheadline.weight(durationSeverity == .regular ? .medium : .bold))
        } else {
            Label(verbatim: TraceValuePlaceholder.unavailable, systemImage: "timer")
                .foregroundStyle(.secondary)
        }
    }
}
