import SwiftUI
import Combine

@MainActor
final class ReplayConfigurationViewModel: ObservableObject {

    private static let bodyDisplayLineMaximumLength = 120

    @Published private(set) var isReplayActive: Bool
    @Published private(set) var queryMatchingMode: ReplayQueryMatchingMode
    @Published private(set) var timelineInteractions: [ReplayInteractionItem] = []
    @Published private(set) var groups: [ReplayInteractionGroup] = []
    @Published private(set) var unmatchedRequests: [ReplayUnmatchedRequestItem] = []
    @Published private(set) var servedCountsByInteractionID: [String: Int] = [:]
    @Published var selectedInteractionDetails: NetworkInteraction?

    var matchingModeTitle: String {
        switch queryMatchingMode {
        case .strict: return "Strict"
        case .ignore: return "Path only"
        }
    }

    var matchingModeDetail: String {
        switch queryMatchingMode {
        case .strict: return "Method, path, query and JSON body"
        case .ignore: return "Method and path"
        }
    }

    var matchingRuleSummaries: [ReplayMatchingRuleSummary] {
        guard queryMatchingMode == .strict else { return [] }

        let matchingConfiguration = replayManager.matchingConfiguration
        return [
            ReplayMatchingRuleSummary(
                title: "Ignored query parameters",
                fieldNames: matchingConfiguration.ignoredQueryParameterNames.sorted()
            ),
            ReplayMatchingRuleSummary(
                title: "Ignored body fields",
                fieldNames: matchingConfiguration.ignoredBodyFieldNames
                    .union(matchingConfiguration.ignoredBodyFieldPaths)
                    .sorted()
            ),
            ReplayMatchingRuleSummary(
                title: "Compared headers",
                fieldNames: matchingConfiguration.comparedHeaderNames.sorted()
            )
        ].filter { !$0.fieldNames.isEmpty }
    }

    var servedResponseCount: Int {
        servedCountsByInteractionID.values.reduce(0, +)
    }

    var unmatchedRequestCount: Int {
        unmatchedRequests.reduce(0) { $0 + $1.occurrenceCount }
    }

    private let replayManager: ReplayManager
    private let activityJournal: ReplayActivityJournal
    private var cancellables = Set<AnyCancellable>()

    init(replayManager: ReplayManager = .shared, activityJournal: ReplayActivityJournal = .shared) {
        self.replayManager = replayManager
        self.activityJournal = activityJournal
        self.isReplayActive = replayManager.isReplayActive
        self.queryMatchingMode = replayManager.queryMatchingMode

        bindState()
        reloadGroups()
    }

    func servedCount(of interaction: ReplayInteractionItem) -> Int {
        servedCountsByInteractionID[interaction.id] ?? 0
    }

    func setInteractionEnabled(_ interactionID: String, isEnabled: Bool) {
        replayManager.setInteractionEnabled(interactionID, isEnabled: isEnabled)
    }

    func selectInteractionForDetails(_ interaction: NetworkInteraction) {
        selectedInteractionDetails = interaction
    }

    func toggleReplayState(isOn: Bool) {
        if isOn {
            return
        }
        replayManager.deactivate()
    }

    func restartFromFirstRecordedResponses() {
        replayManager.restartFromFirstRecordedResponses()
    }

    private func bindState() {
        replayManager.$isReplayActive
            .receive(on: RunLoop.main)
            .sink { [weak self] isActive in
                self?.isReplayActive = isActive
            }
            .store(in: &cancellables)

        replayManager.$queryMatchingMode
            .receive(on: RunLoop.main)
            .sink { [weak self] mode in
                self?.queryMatchingMode = mode
            }
            .store(in: &cancellables)

        Publishers.CombineLatest(
            replayManager.$activeTrace,
            replayManager.$queryMatchingMode
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] _, _ in
            self?.reloadGroups()
        }
        .store(in: &cancellables)

        activityJournal.activityPublisher
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] activity in
                self?.showActivity(activity)
            }
            .store(in: &cancellables)
    }

    private func showActivity(_ activity: ReplayActivity) {
        let recordedInteractionsByID = Dictionary(
            timelineInteractions.map { ($0.id, $0.originalInteraction) },
            uniquingKeysWith: { firstInteraction, _ in firstInteraction }
        )

        servedCountsByInteractionID = activity.servedCountsByInteractionID
        unmatchedRequests = activity.mismatchRecords
            .sorted { $0.lastOccurredAt > $1.lastOccurredAt }
            .map { record in
                let differenceLabels = record.mismatch.differences.map(Self.label(for:)).sorted()
                return ReplayUnmatchedRequestItem(
                    id: ([record.mismatch.route.method, record.mismatch.route.path, record.mismatch.closestInteractionID]
                        + differenceLabels).joined(separator: "|"),
                    method: record.mismatch.route.method,
                    path: record.mismatch.route.path,
                    differenceLabels: differenceLabels,
                    occurrenceCount: record.occurrenceCount,
                    lastOccurredAt: record.lastOccurredAt,
                    closestRecordedInteraction: recordedInteractionsByID[record.mismatch.closestInteractionID]
                )
            }
    }

    private static func label(for difference: ReplayRequestDifference) -> String {
        switch difference {
        case .queryParameter(let name): return "query: \(name)"
        case .header(let name): return "header: \(name)"
        case .bodyField(let path): return "body: \(path)"
        case .body: return "body"
        }
    }

    private func reloadGroups() {
        guard let trace = replayManager.activeTrace else {
            timelineInteractions = []
            groups = []
            return
        }

        let fingerprintBuilder = ReplayRequestFingerprintBuilder(configuration: replayManager.matchingConfiguration)
        let mode = replayManager.queryMatchingMode
        let interactions = trace.screens
            .flatMap(\.networkInteractions)
            .filter { $0.response != nil }
            .sorted { $0.startedAt < $1.startedAt }
            .map { makeReplayInteractionItem(from: $0, mode: mode, fingerprintBuilder: fingerprintBuilder) }
        timelineInteractions = interactions

        groups = Dictionary(grouping: interactions, by: \.groupingKey)
            .map { groupingKey, groupedInteractions in
                ReplayInteractionGroup(
                    id: groupingKey,
                    path: groupedInteractions.first?.path ?? "/",
                    interactions: groupedInteractions.sorted { $0.startedAt < $1.startedAt }
                )
            }
            .sorted { leftGroup, rightGroup in
                let leftGroupFirstInteractionDate = leftGroup.interactions.first?.startedAt ?? .distantPast
                let rightGroupFirstInteractionDate = rightGroup.interactions.first?.startedAt ?? .distantPast
                return leftGroupFirstInteractionDate < rightGroupFirstInteractionDate
            }
    }

    private func makeReplayInteractionItem(
        from interaction: NetworkInteraction,
        mode: ReplayQueryMatchingMode,
        fingerprintBuilder: ReplayRequestFingerprintBuilder
    ) -> ReplayInteractionItem {
        let requestURL = URL(string: interaction.request.url)
        let urlComponents = requestURL.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
        let host = requestURL?.host ?? ""
        let route = ReplayRoute(method: interaction.request.method, path: urlComponents?.path ?? requestURL?.path ?? "/")
        let comparesRequestContent = mode == .strict

        return ReplayInteractionItem(
            id: interaction.id,
            startedAt: interaction.startedAt,
            method: route.method,
            hostAndPath: host.isEmpty ? route.path : "\(host)\(route.path)",
            path: route.path,
            groupingKey: groupingKey(of: interaction, mode: mode, fingerprintBuilder: fingerprintBuilder),
            queryDisplayLine: comparesRequestContent ? queryDisplayLine(from: urlComponents?.queryItems) : nil,
            bodyDisplayLine: comparesRequestContent ? bodyDisplayLine(from: interaction.request.bodyBase64) : nil,
            originalInteraction: interaction
        )
    }

    private func groupingKey(
        of interaction: NetworkInteraction,
        mode: ReplayQueryMatchingMode,
        fingerprintBuilder: ReplayRequestFingerprintBuilder
    ) -> ReplayInteractionGroupingKey {
        guard let signature = fingerprintBuilder.recordedRequestSignature(of: interaction.request) else {
            return .unparsableRequest(interactionID: interaction.id)
        }
        switch mode {
        case .strict: return .signature(signature)
        case .ignore: return .route(signature.route)
        }
    }

    private func queryDisplayLine(from queryItems: [URLQueryItem]?) -> String? {
        guard let queryItems, !queryItems.isEmpty else { return nil }

        return queryItems
            .map { "\($0.name)=\($0.value ?? "")" }
            .sorted()
            .joined(separator: "&")
    }

    private func bodyDisplayLine(from recordedBody: String?) -> String? {
        guard
            let recordedBody,
            !recordedBody.isEmpty,
            !NetworkContentType.isUnsupportedBodyPlaceholder(recordedBody)
        else {
            return nil
        }

        let singleLineBody = recordedBody
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        guard singleLineBody.count > Self.bodyDisplayLineMaximumLength else { return singleLineBody }
        return singleLineBody.prefix(Self.bodyDisplayLineMaximumLength) + "…"
    }
}
