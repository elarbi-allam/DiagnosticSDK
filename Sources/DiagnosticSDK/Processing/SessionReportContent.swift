import Foundation

struct SessionReportSummary {
    let sessionId: String
    let startedAtText: String
    let bundleIdentifier: String
    let appVersionText: String
    let osVersionText: String
    let deviceName: String
    let environmentText: String
    let recordingSDKVersion: String
    let requestCount: Int
    let failedRequestCount: Int
    let screens: [SessionReportScreenHeader]
    let hosts: [SessionReportHost]
    let statusFamilyCounts: [SessionReportStatusFamilyCount]
    let slowestRequests: [SessionReportRequestDuration]
    let failedRequests: [SessionReportFailedRequest]

    private static let slowestRequestLimit = 3

    var applicationText: String {
        [bundleIdentifier, "App \(appVersionText)", osVersionText, deviceName].joined(separator: " · ")
    }

    init(session: SessionTrace, redactor: SessionTraceRedactor) {
        let metadata = session.metadata
        let numberedInteractions = session.screens
            .flatMap(\.networkInteractions)
            .enumerated()
            .map { (number: $0.offset + 1, interaction: $0.element, status: SessionReportStatus(response: $0.element.response)) }
        sessionId = session.sessionId
        startedAtText = SessionReportDateFormatting.dateTimeText(of: session.startedAt)
        bundleIdentifier = metadata.bundleIdentifier ?? TraceMetadata.unavailableValue
        appVersionText = "\(metadata.appVersion) (\(metadata.appBuild ?? TraceMetadata.unavailableValue))"
        osVersionText = "iOS \(metadata.osVersion)"
        deviceName = DeviceModelCatalog.displayName(
            forHardwareIdentifier: metadata.deviceModel,
            isSimulator: metadata.isSimulator ?? false
        )
        environmentText = [metadata.buildConfiguration, metadata.environmentName]
            .map { $0 ?? TraceMetadata.unavailableValue }
            .joined(separator: " · ")
        recordingSDKVersion = metadata.sdkVersion ?? TraceMetadata.unavailableValue
        requestCount = numberedInteractions.count
        screens = session.screens.enumerated().map { index, screen in
            SessionReportScreenHeader(number: index + 1, screen: screen)
        }
        hosts = Dictionary(grouping: numberedInteractions) { SessionReportURLComponents(url: $0.interaction.request.url).host }
            .map { name, interactions in
                SessionReportHost(
                    name: name,
                    requestCount: interactions.count,
                    failedRequestCount: interactions.filter(\.status.isFailure).count
                )
            }
            .sorted { $0.requestCount == $1.requestCount ? $0.name < $1.name : $0.requestCount > $1.requestCount }
        statusFamilyCounts = SessionReportStatusFamily.allCases.compactMap { family in
            let count = numberedInteractions.filter { $0.status.family == family }.count
            return count > 0 ? SessionReportStatusFamilyCount(family: family, count: count) : nil
        }
        slowestRequests = numberedInteractions
            .compactMap { numbered in
                numbered.interaction.durationMs.map { SessionReportRequestDuration(number: numbered.number, durationMs: $0) }
            }
            .sorted { $0.durationMs > $1.durationMs }
            .prefix(Self.slowestRequestLimit)
            .map { $0 }
        failedRequests = numberedInteractions
            .filter(\.status.isFailure)
            .map { numbered in
                let url = redactor.redactingURL(numbered.interaction.request.url)
                let errorDescription = numbered.interaction.response?.errorDescription.map(redactor.invalidatingTokenSignatures)
                return SessionReportFailedRequest(
                    number: numbered.number,
                    path: RequestURLParts(urlString: url)?.path ?? url,
                    reason: numbered.status.family == .failed ? errorDescription ?? numbered.status.text : numbered.status.label
                )
            }
        failedRequestCount = failedRequests.count
    }
}

struct SessionReportHost {
    let name: String
    let requestCount: Int
    let failedRequestCount: Int
}

struct SessionReportStatusFamilyCount {
    let family: SessionReportStatusFamily
    let count: Int
}

struct SessionReportRequestDuration {
    let number: Int
    let durationMs: Int
}

struct SessionReportFailedRequest {
    let number: Int
    let path: String
    let reason: String
}

enum SessionReportStatusFamily: String, CaseIterable {
    case success = "2xx"
    case redirection = "3xx"
    case clientError = "4xx"
    case serverError = "5xx"
    case failed = "Failed"
}

struct SessionReportURLComponents {
    let host: String
    let pathAndQuery: String

    init(url: String) {
        guard let components = URLComponents(string: url), let host = components.host else {
            self.host = "Unknown host"
            pathAndQuery = url
            return
        }
        self.host = host
        let path = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
        pathAndQuery = components.percentEncodedQuery.map { "\(path)?\($0)" } ?? path
    }
}

struct SessionReportScreenHeader {
    let number: Int
    let name: String
    let shortName: String
    let enteredAtText: String
    let requestCount: Int

    var requestCountText: String {
        SessionReportCountFormatting.text(count: requestCount, noun: "request")
    }

    init(number: Int, screen: ScreenNode) {
        self.number = number
        name = screen.name
        shortName = screen.name.split(separator: ".").last.map(String.init) ?? screen.name
        enteredAtText = SessionReportDateFormatting.timeText(of: screen.enteredAt)
        requestCount = screen.networkInteractions.count
    }
}

enum SessionReportStatus {
    case success(Int)
    case redirection(Int)
    case clientError(Int)
    case serverError(Int)
    case transportFailure
    case noResponse

    init(response: ResponseDetails?) {
        guard let response, !response.isInterruptedCapture else {
            self = .noResponse
            return
        }
        switch response.status {
        case 200..<300: self = .success(response.status)
        case 300..<400: self = .redirection(response.status)
        case 400..<500: self = .clientError(response.status)
        case 500...: self = .serverError(response.status)
        default: self = .transportFailure
        }
    }

    var label: String {
        reasonPhrase.map { "\(text) \($0)" } ?? text
    }

    var reasonPhrase: String? {
        switch self {
        case .success(let code), .redirection(let code), .clientError(let code), .serverError(let code):
            return Self.reasonPhrase(ofStatusCode: code)
        case .transportFailure, .noResponse:
            return nil
        }
    }

    static func reasonPhrase(ofStatusCode statusCode: Int) -> String? {
        reasonPhrases[statusCode]
    }

    private static let reasonPhrases: [Int: String] = [
        200: "OK", 201: "Created", 202: "Accepted", 204: "No Content", 206: "Partial Content",
        301: "Moved Permanently", 302: "Found", 303: "See Other", 304: "Not Modified", 307: "Temporary Redirect",
        308: "Permanent Redirect", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found",
        405: "Method Not Allowed", 408: "Request Timeout", 409: "Conflict", 410: "Gone", 413: "Payload Too Large",
        415: "Unsupported Media Type", 422: "Unprocessable Content", 429: "Too Many Requests",
        500: "Internal Server Error", 501: "Not Implemented", 502: "Bad Gateway", 503: "Service Unavailable",
        504: "Gateway Timeout"
    ]

    var text: String {
        switch self {
        case .success(let code), .redirection(let code), .clientError(let code), .serverError(let code):
            return "\(code)"
        case .transportFailure:
            return "FAILED"
        case .noResponse:
            return "NO RESPONSE"
        }
    }

    var family: SessionReportStatusFamily {
        switch self {
        case .success: return .success
        case .redirection: return .redirection
        case .clientError: return .clientError
        case .serverError: return .serverError
        case .transportFailure, .noResponse: return .failed
        }
    }

    var isFailure: Bool {
        switch self {
        case .success, .redirection: return false
        case .clientError, .serverError, .transportFailure, .noResponse: return true
        }
    }
}

enum SessionReportBody {
    case json(String)
    case text(String)
    case placeholder(String)
}

enum SessionReportBodySyntax: String {
    case json
    case markup
    case formFields = "form-fields"

    init?(plainTextOf contentKind: NetworkContentKind?) {
        switch contentKind {
        case .xml, .html: self = .markup
        case .formURLEncoded: self = .formFields
        default: return nil
        }
    }
}

struct SessionReportMessage {
    let headers: [(name: String, value: String)]
    let bodyTitleParts: [String]
    let body: SessionReportBody
    let bodySyntax: SessionReportBodySyntax?
    let hasBody: Bool

    var bodyTitle: String {
        bodyTitleParts.joined(separator: " · ")
    }

    init(request: RequestDetails) {
        self.init(
            headers: request.headers,
            contentType: request.contentType,
            bodyData: request.bodyData,
            sizeBytes: request.bodySizeBytes,
            formattedBody: request.formattedBody
        )
    }

    init(response: ResponseDetails) {
        self.init(
            headers: response.headers,
            contentType: response.contentType,
            bodyData: response.bodyData,
            sizeBytes: response.bodySizeBytes,
            formattedBody: response.formattedBody
        )
    }

    private init(
        headers: [String: String]?,
        contentType: String?,
        bodyData: Data?,
        sizeBytes: Int,
        formattedBody: FormattedHTTPBody
    ) {
        self.headers = (headers ?? [:])
            .sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
            .map { (name: $0.key, value: $0.value) }
        hasBody = sizeBytes > 0
        let contentKind = hasBody ? NetworkContentType.kind(ofContentType: contentType, sniffing: bodyData) : nil
        bodyTitleParts = contentKind.map { [$0.displayName, CapturedBodyPresentation.formattedByteCount(sizeBytes)] } ?? ["Empty"]
        switch formattedBody {
        case .empty:
            body = .placeholder("No body")
            bodySyntax = nil
        case .json(let document):
            body = .json(document.prettyJSON)
            bodySyntax = .json
        case .plain(let text):
            body = .text(text)
            bodySyntax = SessionReportBodySyntax(plainTextOf: contentKind)
        case .notCaptured(let message):
            body = .placeholder(message)
            bodySyntax = nil
        }
    }
}

struct SessionReportEntry {
    let number: Int
    let method: String
    let url: String
    let host: String
    let pathAndQuery: String
    let urlParts: RequestURLParts?
    let status: SessionReportStatus
    let durationMs: Int?
    let durationText: String
    let startedAtText: String
    let request: SessionReportMessage
    let response: SessionReportMessage?
    let errorDescription: String?
    let timingRows: [NetworkTimingRow]
    let curlCommand: String

    init(number: Int, interaction: NetworkInteraction) {
        self.number = number
        method = interaction.request.method.uppercased()
        url = interaction.request.url
        let urlComponents = SessionReportURLComponents(url: interaction.request.url)
        host = urlComponents.host
        pathAndQuery = urlComponents.pathAndQuery
        urlParts = RequestURLParts(urlString: interaction.request.url)
        status = SessionReportStatus(response: interaction.response)
        durationMs = interaction.durationMs
        durationText = interaction.durationMs.map { "\($0) ms" } ?? "—"
        startedAtText = SessionReportDateFormatting.timeText(of: interaction.startedAt)
        request = SessionReportMessage(request: interaction.request)
        switch status {
        case .transportFailure, .noResponse:
            response = nil
        case .success, .redirection, .clientError, .serverError:
            response = interaction.response.map(SessionReportMessage.init(response:))
        }
        errorDescription = interaction.response?.errorDescription
        timingRows = NetworkTimingRowsBuilder.makeRows(for: interaction.timing)
        curlCommand = CurlCommandBuilder.command(for: interaction.request)
    }
}

enum SessionReportCountFormatting {
    static func text(count: Int, noun: String) -> String {
        "\(count) \(Self.noun(noun, count: count))"
    }

    static func noun(_ noun: String, count: Int) -> String {
        "\(noun)\(count == 1 ? "" : "s")"
    }
}

enum SessionReportDateFormatting {
    private static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMM d, yyyy 'at' HH:mm:ss"
        return formatter
    }()

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss.SSS"
        return formatter
    }()

    static func dateTimeText(of date: Date) -> String {
        dateTimeFormatter.string(from: date)
    }

    static func timeText(of date: Date) -> String {
        timeFormatter.string(from: date)
    }
}
