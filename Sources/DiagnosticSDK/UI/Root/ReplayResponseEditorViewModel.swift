import Combine
import Foundation
import SwiftUI

struct ReplayResponseEditorTarget: Identifiable {
    let interactionID: String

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

enum ReplayEditableTreeScope: Hashable {
    case headers
    case body
}

private struct ReplayEditableResponse: Equatable {
    var statusCode: Int
    var headers: [String: String]
    var body: ReplayEditableBody

    static let emptyJSONResponse = ReplayEditableResponse(
        statusCode: 200,
        headers: ["Content-Type": "application/json"],
        body: .structured(.json, .object([]))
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
            body: ReplayEditableBody(
                storedValue: recordedResponse.bodyBase64,
                encoding: recordedResponse.bodyEncoding,
                contentType: NetworkContentType.contentTypeHeader(in: headers)
            )
        )
    }

    init(responseOverride: ReplayResponseOverride) {
        self.init(
            statusCode: responseOverride.status,
            headers: responseOverride.headers,
            body: ReplayEditableBody(
                storedValue: responseOverride.body,
                encoding: .text,
                contentType: NetworkContentType.contentTypeHeader(in: responseOverride.headers)
            )
        )
    }

    var headersTreeValue: DiagnosticJSONValue {
        .object(headers
            .sorted { $0.key.localizedCaseInsensitiveCompare($1.key) == .orderedAscending }
            .map { DiagnosticJSONMember(key: $0.key, value: .string($0.value)) })
    }
}

private enum ReplayResponseEditorContent: Equatable {
    case response(statusCode: Int, headersValue: DiagnosticJSONValue, bodyContent: ReplayEditableBodyContent, bodyValue: DiagnosticJSONValue)
    case networkFailure(ReplaySimulatedNetworkFailure)

    init(
        mode: ReplayResponseEditorMode,
        statusCode: Int,
        headersTree: ReplayEditableTree,
        bodyContent: ReplayEditableBodyContent,
        bodyTree: ReplayEditableTree,
        simulatedNetworkFailure: ReplaySimulatedNetworkFailure?
    ) {
        if mode == .networkFailure, let simulatedNetworkFailure {
            self = .networkFailure(simulatedNetworkFailure)
        } else {
            self = .response(statusCode: statusCode, headersValue: headersTree.value, bodyContent: bodyContent, bodyValue: bodyTree.value)
        }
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
    @Published private(set) var headersTree: ReplayEditableTree
    @Published private(set) var bodyContent: ReplayEditableBodyContent
    @Published private(set) var bodyTree: ReplayEditableTree
    @Published var simulatedNetworkFailure: ReplaySimulatedNetworkFailure?

    private let interactionID: String
    private let originalResponse: ReplayEditableResponse?
    private let originalNetworkFailure: ReplaySimulatedNetworkFailure?
    private let initialContent: ReplayResponseEditorContent
    private let replayManager: ReplayManager

    init(target: ReplayResponseEditorTarget, replayManager: ReplayManager = .shared) {
        let originalInteraction = replayManager.originalInteraction(withID: target.interactionID)
        let responseOverride = replayManager.responseOverride(forInteractionID: target.interactionID)
        let originalResponse = ReplayEditableResponse(recordedResponse: originalInteraction?.response)
        let originalNetworkFailure = originalInteraction?.response?.networkError.flatMap(ReplaySimulatedNetworkFailure.init(capturedNetworkError:))
        let editedResponse = responseOverride.flatMap { $0.networkError == nil ? ReplayEditableResponse(responseOverride: $0) : nil }
            ?? originalResponse
            ?? .emptyJSONResponse
        let editedNetworkFailure = responseOverride.map { $0.networkError.flatMap(ReplaySimulatedNetworkFailure.init(capturedNetworkError:)) }
            ?? originalNetworkFailure

        self.interactionID = target.interactionID
        self.replayManager = replayManager
        self.originalResponse = originalResponse
        self.originalNetworkFailure = originalNetworkFailure
        self.wasModifiedBeforeEditing = responseOverride != nil
        self.endpointTitle = originalInteraction
            .flatMap { ReplayEndpoint(recordedRequest: $0.request) }
            .map { "\($0.method) \($0.path)" } ?? ""
        let mode: ReplayResponseEditorMode = editedNetworkFailure == nil ? .response : .networkFailure
        let headersTree = ReplayEditableTree(
            value: editedResponse.headersTreeValue,
            originalValue: originalResponse?.headersTreeValue,
            allowsTypeChanges: false,
            startsCollapsed: true
        )
        let (bodyContent, bodyTree) = Self.editingState(of: editedResponse.body, originalBody: originalResponse?.body)
        self.mode = mode
        self.statusCode = editedResponse.statusCode
        self.headersTree = headersTree
        self.bodyContent = bodyContent
        self.bodyTree = bodyTree
        self.simulatedNetworkFailure = editedNetworkFailure
        self.initialContent = ReplayResponseEditorContent(
            mode: mode,
            statusCode: editedResponse.statusCode,
            headersTree: headersTree,
            bodyContent: bodyContent,
            bodyTree: bodyTree,
            simulatedNetworkFailure: editedNetworkFailure
        )
    }

    static func statusTitle(of statusCode: Int) -> String {
        SessionReportStatus.reasonPhrase(ofStatusCode: statusCode) ?? HTTPURLResponse.localizedString(forStatusCode: statusCode).capitalized
    }

    var hasUnsavedChanges: Bool {
        currentContent != initialContent
    }

    var isStatusCodeModified: Bool {
        statusCode != originalResponse?.statusCode
    }

    func tree(in scope: ReplayEditableTreeScope) -> ReplayEditableTree {
        switch scope {
        case .headers: return headersTree
        case .body: return bodyTree
        }
    }

    func rowActions(in scope: ReplayEditableTreeScope) -> ReplayJSONRowActions {
        ReplayJSONRowActions(
            onTap: { row in self.updateTree(in: scope) { $0.handleTap(on: row) } },
            onBeginEditingValue: { path in self.updateTree(in: scope) { $0.beginEditingValue(at: path) } },
            onBeginRenamingKey: { path in self.updateTree(in: scope) { $0.beginRenamingKey(at: path) } },
            onCancelEditing: { self.updateTree(in: scope) { $0.endEditing() } },
            onCommitValueText: { text, path in self.updateTree(in: scope) { $0.commitEditedValueText(text, at: path) } },
            onCommitKey: { key, path in self.updateTree(in: scope) { $0.commitRenamedKey(key, at: path) } },
            onReplaceValue: { value, path in self.updateTree(in: scope) { $0.replaceValue(at: path, with: value) } },
            onAddMember: { path in self.updateTree(in: scope) { $0.addMember(toObjectAt: path) } },
            onAppendElement: { path in self.updateTree(in: scope) { $0.appendElement(toArrayAt: path) } },
            onRemove: { path in self.updateTree(in: scope) { $0.removeValue(at: path) } }
        )
    }

    func replaceBodyWithEmptyJSONObject() {
        (bodyContent, bodyTree) = Self.editingState(of: .structured(.json, .object([])), originalBody: originalResponse?.body)
    }

    func replaceBodyWithInvalidJSON() {
        bodyContent = .text(Self.invalidJSONBody)
    }

    func removeBody() {
        bodyContent = .none
    }

    func save() {
        replayManager.setResponseOverride(editedResponseOverride, forInteractionID: interactionID)
    }

    func restoreOriginal() {
        replayManager.setResponseOverride(nil, forInteractionID: interactionID)
    }

    private func updateTree(in scope: ReplayEditableTreeScope, _ update: (inout ReplayEditableTree) -> Void) {
        switch scope {
        case .headers:
            update(&headersTree)
            if headersTree.editingTarget != nil { bodyTree.endEditing() }
        case .body:
            update(&bodyTree)
            if bodyTree.editingTarget != nil { headersTree.endEditing() }
        }
    }

    private static func editingState(
        of body: ReplayEditableBody,
        originalBody: ReplayEditableBody?
    ) -> (ReplayEditableBodyContent, ReplayEditableTree) {
        let emptyTree = ReplayEditableTree(value: .object([]), originalValue: nil, allowsTypeChanges: false)
        switch body {
        case .none:
            return (.none, emptyTree)
        case .binary:
            return (.binary, emptyTree)
        case .text(let text):
            return (.text(text), emptyTree)
        case .structured(let format, let value):
            let originalValue: DiagnosticJSONValue?
            if case .structured(format, let originalStructuredValue)? = originalBody {
                originalValue = originalStructuredValue
            } else {
                originalValue = nil
            }
            let tree = ReplayEditableTree(value: value, originalValue: originalValue, allowsTypeChanges: format.allowsTypeChanges)
            return (.structured(format), tree)
        }
    }

    private var currentContent: ReplayResponseEditorContent {
        ReplayResponseEditorContent(
            mode: mode,
            statusCode: statusCode,
            headersTree: headersTree,
            bodyContent: bodyContent,
            bodyTree: bodyTree,
            simulatedNetworkFailure: simulatedNetworkFailure
        )
    }

    private var editedBody: ReplayEditableBody {
        switch bodyContent {
        case .none: return .none
        case .binary: return .binary
        case .text(let text): return .text(text)
        case .structured(let format): return .structured(format, bodyTree.value)
        }
    }

    private var editedResponseOverride: ReplayResponseOverride? {
        guard mode == .networkFailure, let simulatedNetworkFailure else { return editedResponseContentOverride }
        guard simulatedNetworkFailure != originalNetworkFailure else { return nil }
        return ReplayResponseOverride(
            networkError: simulatedNetworkFailure.capturedNetworkError,
            networkErrorDescription: simulatedNetworkFailure.systemErrorDescription
        )
    }

    private var editedResponseContentOverride: ReplayResponseOverride? {
        let editedResponse = ReplayEditableResponse(statusCode: statusCode, headers: editedHeaders, body: editedBody)
        guard editedResponse != originalResponse else { return nil }
        return ReplayResponseOverride(status: statusCode, headers: editedHeaders, body: editedBody.storedText)
    }

    private var editedHeaders: [String: String] {
        guard case .object(let members) = headersTree.value else { return [:] }
        return members.reduce(into: [:]) { editedHeaders, member in
            let headerName = member.key.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !headerName.isEmpty else { return }
            editedHeaders[headerName] = member.value.editableText ?? DiagnosticJSONPrinter.compactText(of: member.value)
        }
    }
}
