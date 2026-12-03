import Foundation
import Combine

struct NetworkInteractionDetailContent {
    let requestHeaders: FormattedHTTPHeaders
    let requestBody: FormattedHTTPBody
    let requestBodyNotice: String?
    let requestTokens: [DecodedTokenItem]
    let responseHeaders: FormattedHTTPHeaders
    let responseBody: FormattedHTTPBody
    let responseBodyNotice: String?
    let responseTokens: [DecodedTokenItem]
    let responseError: FormattedHTTPBody
    let timingRows: [NetworkTimingRow]

    init(interaction: NetworkInteraction) {
        let request = interaction.request
        let response = interaction.response
        requestHeaders = HTTPPayloadFormatter.format(headers: request.headers)
        requestBody = request.formattedBody.withReplayFieldEndpoint(ReplayEndpoint(recordedRequest: request))
        requestBodyNotice = request.bodyTruncationNotice
        requestTokens = DecodedTokenExtractor.extract(
            headers: request.headers,
            bodyData: request.bodyData,
            sourcePrefix: "Request"
        )
        responseHeaders = HTTPPayloadFormatter.format(headers: response?.headers)
        responseBody = response?.formattedBody ?? .empty
        responseBodyNotice = response?.bodyTruncationNotice
        responseTokens = response.map {
            DecodedTokenExtractor.extract(headers: $0.headers, bodyData: $0.bodyData, sourcePrefix: "Response")
        } ?? []
        responseError = HTTPPayloadFormatter.format(text: response?.errorDescription)
        timingRows = NetworkTimingRowsBuilder.makeRows(for: interaction.timing)
    }
}

enum NetworkInteractionDetailTab: String, CaseIterable, Identifiable {
    case summary = "Summary"
    case request = "Request"
    case response = "Response"
    case timing = "Timing"

    var id: Self { self }
}

struct NetworkInteractionShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

@MainActor
final class NetworkInteractionDetailViewModel: ObservableObject {
    private static let synchronousFormattingByteLimit = 16 * 1024

    @Published private(set) var interaction: NetworkInteraction?
    @Published private(set) var content: NetworkInteractionDetailContent?
    @Published private(set) var requestURLParts: RequestURLParts?
    @Published var selectedTab: NetworkInteractionDetailTab = .summary
    @Published var shareItem: NetworkInteractionShareItem?
    @Published var shareErrorMessage: String?

    private let interactionId: String
    private let store: DiagnosticSessionStore?
    private let captureSource: TraceCaptureSource
    private var storeUpdateCancellable: AnyCancellable?
    private var contentFormattingTask: Task<Void, Never>?
    private var hasStarted = false
    private var hasSelectedInitialTab = false

    init(interactionId: String, store: DiagnosticSessionStore) {
        self.interactionId = interactionId
        self.store = store
        self.captureSource = .liveSession
    }

    init(archivedInteraction: NetworkInteraction) {
        self.interactionId = archivedInteraction.id
        self.store = nil
        self.captureSource = .archivedTrace
        self.interaction = archivedInteraction
        self.requestURLParts = RequestURLParts(urlString: archivedInteraction.request.url)
        selectInitialTabIfNeeded(for: archivedInteraction)
    }

    func responseAvailability(of interaction: NetworkInteraction) -> ResponseAvailability {
        ResponseAvailability(response: interaction.response, captureSource: captureSource)
    }

    func displayedStatus(of interaction: NetworkInteraction) -> String {
        guard responseAvailability(of: interaction) == .received, let response = interaction.response else {
            return TraceValuePlaceholder.unavailable
        }
        return SessionReportStatus(response: response).reasonPhrase.map { "\(response.status) \($0)" } ?? "\(response.status)"
    }

    func displayedResponseSize(of interaction: NetworkInteraction) -> String {
        guard responseAvailability(of: interaction) == .received, let response = interaction.response else {
            return TraceValuePlaceholder.unavailable
        }
        return CapturedBodyPresentation.formattedByteCount(response.bodySizeBytes)
    }

    func statusReasonPhrase(of interaction: NetworkInteraction) -> String? {
        guard responseAvailability(of: interaction) == .received else { return nil }
        return SessionReportStatus(response: interaction.response).reasonPhrase
    }

    var curlCommand: String? {
        interaction.map { CurlCommandBuilder.command(for: $0.request) }
    }

    var copyableResponseBody: String? {
        content?.responseBody.copyableText
    }

    func shareRequestReport() {
        guard let interaction else { return }
        shareErrorMessage = nil
        Task { [weak self] in
            let reportResult = await Task.detached(priority: .userInitiated) {
                Result {
                    try SessionReportWriter.writeRequestReport(
                        of: interaction,
                        redaction: DiagnosticConfiguration.current.exportRedaction
                    )
                }
            }.value
            switch reportResult {
            case .success(let reportURL):
                self?.shareItem = NetworkInteractionShareItem(url: reportURL)
            case .failure:
                self?.shareErrorMessage = "The request could not be prepared for sharing."
            }
        }
    }

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        if let interaction {
            formatContent(for: interaction)
        } else {
            refreshFromStore()
        }
        observeStoreUntilResponseIsCaptured()
    }

    private func observeStoreUntilResponseIsCaptured() {
        guard store != nil, interaction?.response == nil else { return }
        storeUpdateCancellable = NotificationCenter.default
            .publisher(for: .diagnosticSessionStoreDidUpdate)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshFromStore()
            }
    }

    private func refreshFromStore() {
        guard let store, let latestInteraction = store.getInteraction(byId: interactionId) else { return }
        guard interaction.map(NetworkInteractionCaptureSignature.init) != NetworkInteractionCaptureSignature(latestInteraction) else { return }
        if interaction?.request.url != latestInteraction.request.url {
            requestURLParts = RequestURLParts(urlString: latestInteraction.request.url)
        }
        interaction = latestInteraction
        selectInitialTabIfNeeded(for: latestInteraction)
        formatContent(for: latestInteraction)
        if latestInteraction.response != nil {
            storeUpdateCancellable = nil
        }
    }

    private func formatContent(for interaction: NetworkInteraction) {
        contentFormattingTask?.cancel()
        if Self.capturedBodyByteCount(of: interaction) <= Self.synchronousFormattingByteLimit {
            content = NetworkInteractionDetailContent(interaction: interaction)
            return
        }
        content = nil
        contentFormattingTask = Task { [weak self] in
            let formattedContent = await Task.detached(priority: .userInitiated) {
                NetworkInteractionDetailContent(interaction: interaction)
            }.value
            guard !Task.isCancelled else { return }
            self?.content = formattedContent
        }
    }

    private func selectInitialTabIfNeeded(for interaction: NetworkInteraction) {
        guard !hasSelectedInitialTab else { return }
        hasSelectedInitialTab = true
        switch SessionReportStatus(response: interaction.response) {
        case .clientError, .serverError, .transportFailure:
            selectedTab = .response
        case .success, .redirection, .noResponse:
            selectedTab = .summary
        }
    }

    private static func capturedBodyByteCount(of interaction: NetworkInteraction) -> Int {
        interaction.request.bodySizeBytes + (interaction.response?.bodySizeBytes ?? 0)
    }
}

private struct NetworkInteractionCaptureSignature: Equatable {
    let responseStatus: Int?
    let responseBodySizeBytes: Int?
    let responseErrorDescription: String?
    let durationMs: Int?
    let timing: NetworkTiming?

    init(_ interaction: NetworkInteraction) {
        responseStatus = interaction.response?.status
        responseBodySizeBytes = interaction.response?.bodySizeBytes
        responseErrorDescription = interaction.response?.errorDescription
        durationMs = interaction.durationMs
        timing = interaction.timing
    }
}
