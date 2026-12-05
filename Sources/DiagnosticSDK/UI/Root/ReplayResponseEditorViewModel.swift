import Combine
import Foundation
import SwiftUI

struct ReplayResponseEditorTarget: Identifiable {
    let interactionID: String
    let initialMode: ReplayResponseEditorMode

    var id: String { interactionID }
}

enum ReplayResponseEditorMode: Hashable {
    case response
    case networkFailure
}

enum ReplaySimulatedNetworkFailure: CaseIterable, Identifiable {
    case timedOut
    case notConnectedToInternet
    case networkConnectionLost
    case cannotFindHost
    case secureConnectionFailed

    var id: Self { self }

    var code: URLError.Code {
        switch self {
        case .timedOut: return .timedOut
        case .notConnectedToInternet: return .notConnectedToInternet
        case .networkConnectionLost: return .networkConnectionLost
        case .cannotFindHost: return .cannotFindHost
        case .secureConnectionFailed: return .secureConnectionFailed
        }
    }

    var title: String {
        switch self {
        case .timedOut: return "Request timed out"
        case .notConnectedToInternet: return "No internet connection"
        case .networkConnectionLost: return "Connection lost"
        case .cannotFindHost: return "Server not found"
        case .secureConnectionFailed: return "Secure connection failed"
        }
    }

    var symbolName: String {
        switch self {
        case .timedOut: return "hourglass"
        case .notConnectedToInternet: return "wifi.slash"
        case .networkConnectionLost: return "bolt.horizontal.circle"
        case .cannotFindHost: return "questionmark.circle"
        case .secureConnectionFailed: return "lock.slash"
        }
    }

    var systemErrorDescription: String {
        switch self {
        case .timedOut: return "The request timed out."
        case .notConnectedToInternet: return "The Internet connection appears to be offline."
        case .networkConnectionLost: return "The network connection was lost."
        case .cannotFindHost: return "A server with the specified hostname could not be found."
        case .secureConnectionFailed: return "An SSL error has occurred and a secure connection to the server cannot be made."
        }
    }

    var capturedNetworkError: CapturedNetworkError {
        CapturedNetworkError(domain: NSURLErrorDomain, code: code.rawValue)
    }

    init?(capturedNetworkError: CapturedNetworkError) {
        guard let failure = Self.allCases.first(where: { $0.capturedNetworkError == capturedNetworkError }) else { return nil }
        self = failure
    }
}

struct ReplayEditableHeader: Identifiable, Equatable {
    let id = UUID()
    var name: String
    var value: String
}

enum ReplayEditableBody: Equatable {
    case none
    case json(DiagnosticJSONValue)
    case text(String)
    case binary

    init(storedValue: String?, encoding: CapturedBodyEncoding?) {
        guard let storedValue else {
            self = .none
            return
        }
        let bodyData = encoding == .base64 ? Data(base64Encoded: storedValue) : Data(storedValue.utf8)
        guard let bodyData else {
            self = .binary
            return
        }
        if let jsonValue = DiagnosticJSONParser.parse(bodyData) {
            self = .json(jsonValue)
        } else if let text = String(data: bodyData, encoding: .utf8) {
            self = .text(text)
        } else {
            self = .binary
        }
    }

    var storedText: String? {
        switch self {
        case .none, .binary: return nil
        case .json(let jsonValue): return DiagnosticJSONPrinter.compactText(of: jsonValue)
        case .text(let text): return text
        }
    }
}

private struct ReplayEditableResponse: Equatable {
    var statusCode: Int
    var headers: [String: String]
    var body: ReplayEditableBody

    static let emptyJSONResponse = ReplayEditableResponse(
        statusCode: 200,
        headers: ["Content-Type": "application/json"],
        body: .json(.object([]))
    )

    init(statusCode: Int, headers: [String: String], body: ReplayEditableBody) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
    }

    init?(recordedResponse: ResponseDetails?) {
        guard let recordedResponse, let headers = recordedResponse.headers, !headers.isEmpty else { return nil }
        self.init(
            statusCode: recordedResponse.status,
            headers: headers,
            body: ReplayEditableBody(storedValue: recordedResponse.bodyBase64, encoding: recordedResponse.bodyEncoding)
        )
    }

    init(responseOverride: ReplayResponseOverride) {
        self.init(
            statusCode: responseOverride.status,
            headers: responseOverride.headers,
            body: ReplayEditableBody(storedValue: responseOverride.body, encoding: .text)
        )
    }
}

@MainActor
final class ReplayResponseEditorViewModel: ObservableObject {
    static let commonStatusCodes = [200, 201, 204, 301, 304, 400, 401, 403, 404, 409, 422, 429, 500, 502, 503, 504]
    private static let invalidJSONBody = "{\"error\": "

    let endpointTitle: String
    let wasModifiedBeforeEditing: Bool
    @Published var mode: ReplayResponseEditorMode
    @Published var statusCode: Int
    @Published var headers: [ReplayEditableHeader]
    @Published private(set) var body: ReplayEditableBody
    @Published private(set) var expandedJSONPaths: Set<DiagnosticJSONPath>
    @Published var simulatedNetworkFailure: ReplaySimulatedNetworkFailure

    private let interactionID: String
    private let originalResponse: ReplayEditableResponse?
    private let replayManager: ReplayManager

    init(target: ReplayResponseEditorTarget, replayManager: ReplayManager = .shared) {
        let originalInteraction = replayManager.originalInteraction(withID: target.interactionID)
        let responseOverride = replayManager.responseOverride(forInteractionID: target.interactionID)
        let originalResponse = ReplayEditableResponse(recordedResponse: originalInteraction?.response)
        let editedResponse = responseOverride.flatMap { $0.networkError == nil ? ReplayEditableResponse(responseOverride: $0) : nil }
            ?? originalResponse
            ?? .emptyJSONResponse
        let editedNetworkFailure = responseOverride?.networkError.flatMap(ReplaySimulatedNetworkFailure.init(capturedNetworkError:))

        self.interactionID = target.interactionID
        self.replayManager = replayManager
        self.originalResponse = originalResponse
        self.wasModifiedBeforeEditing = responseOverride != nil
        self.endpointTitle = originalInteraction
            .flatMap { ReplayEndpoint(recordedRequest: $0.request) }
            .map { "\($0.method) \($0.path)" } ?? ""
        self.mode = editedNetworkFailure == nil ? target.initialMode : .networkFailure
        self.statusCode = editedResponse.statusCode
        self.headers = editedResponse.headers
            .sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
            .map { ReplayEditableHeader(name: $0.key, value: $0.value) }
        self.body = editedResponse.body
        self.simulatedNetworkFailure = editedNetworkFailure ?? .timedOut
        if case .json(let jsonValue) = editedResponse.body {
            self.expandedJSONPaths = DiagnosticJSONTree.initiallyExpandedPaths(of: jsonValue)
        } else {
            self.expandedJSONPaths = []
        }
    }

    var jsonRows: [DiagnosticJSONTreeRow] {
        guard case .json(let jsonValue) = body else { return [] }
        return DiagnosticJSONTree.rows(of: jsonValue, expandedPaths: expandedJSONPaths)
    }

    func isModified(_ row: DiagnosticJSONTreeRow) -> Bool {
        guard case .json(let originalJSONValue) = originalResponse?.body else { return true }
        return originalJSONValue.value(at: row.path) != row.value
    }

    static func statusTitle(of statusCode: Int) -> String {
        SessionReportStatus.reasonPhrase(ofStatusCode: statusCode) ?? HTTPURLResponse.localizedString(forStatusCode: statusCode).capitalized
    }

    var isStatusCodeModified: Bool {
        statusCode != originalResponse?.statusCode
    }

    func toggleExpansion(of path: DiagnosticJSONPath) {
        if expandedJSONPaths.contains(path) {
            expandedJSONPaths.remove(path)
        } else {
            expandedJSONPaths.insert(path)
        }
    }

    func setJSONValue(_ newValue: DiagnosticJSONValue, at path: DiagnosticJSONPath) {
        guard case .json(let jsonValue) = body, jsonValue.value(at: path) != newValue else { return }
        body = .json(jsonValue.replacingValue(at: path, with: newValue))
    }

    func removeJSONValue(at path: DiagnosticJSONPath) {
        guard case .json(let jsonValue) = body else { return }
        body = .json(jsonValue.removingValue(at: path))
    }

    func setBodyText(_ text: String) {
        body = .text(text)
    }

    func replaceBodyWithInvalidJSON() {
        body = .text(Self.invalidJSONBody)
    }

    func replaceBodyWithEmptyJSONObject() {
        body = .json(.object([]))
        expandedJSONPaths = [.root]
    }

    func removeBody() {
        body = .none
    }

    func addHeader() {
        headers.append(ReplayEditableHeader(name: "", value: ""))
    }

    func removeHeaders(at offsets: IndexSet) {
        headers.remove(atOffsets: offsets)
    }

    func save() {
        replayManager.setResponseOverride(editedResponseOverride, forInteractionID: interactionID)
    }

    func restoreOriginal() {
        replayManager.setResponseOverride(nil, forInteractionID: interactionID)
    }

    private var editedResponseOverride: ReplayResponseOverride? {
        switch mode {
        case .networkFailure:
            return ReplayResponseOverride(
                networkError: simulatedNetworkFailure.capturedNetworkError,
                networkErrorDescription: simulatedNetworkFailure.systemErrorDescription
            )
        case .response:
            let editedResponse = ReplayEditableResponse(statusCode: statusCode, headers: editedHeaders, body: body)
            guard editedResponse != originalResponse else { return nil }
            return ReplayResponseOverride(status: statusCode, headers: editedHeaders, body: body.storedText)
        }
    }

    private var editedHeaders: [String: String] {
        headers.reduce(into: [:]) { editedHeaders, header in
            let headerName = header.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !headerName.isEmpty else { return }
            editedHeaders[headerName] = header.value
        }
    }
}
