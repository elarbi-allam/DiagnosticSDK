import Foundation
import Combine

struct ReplayEndpointRulesTarget: Identifiable, Equatable {
    let endpoint: ReplayEndpoint
    let recordedInteraction: NetworkInteraction?

    var id: ReplayEndpoint { endpoint }

    static func == (leftTarget: ReplayEndpointRulesTarget, rightTarget: ReplayEndpointRulesTarget) -> Bool {
        leftTarget.endpoint == rightTarget.endpoint
            && leftTarget.recordedInteraction?.id == rightTarget.recordedInteraction?.id
    }
}

@MainActor
final class ReplayEndpointRulesViewModel: ObservableObject {
    @Published private(set) var sectionRules: [ReplayEndpointSectionRules] = []
    @Published private(set) var baseURL: ReplayBaseURL?
    @Published private(set) var baseURLError: ReplayBaseURLError?

    let endpoint: ReplayEndpoint
    let recordedInteraction: NetworkInteraction?

    private let replayManager: ReplayManager
    private let recordedDescription: ReplayRequestDescription?
    private var matchingRules: ReplayMatchingRules
    private var stateCancellable: AnyCancellable?

    init(target: ReplayEndpointRulesTarget, replayManager: ReplayManager = .shared) {
        self.endpoint = target.endpoint
        self.recordedInteraction = target.recordedInteraction
        self.replayManager = replayManager
        self.recordedDescription = target.recordedInteraction.flatMap { ReplayRequestDescription(recordedRequest: $0.request) }
        self.matchingRules = replayManager.matchingRules
        reloadSectionRules()

        stateCancellable = replayManager.replayNetworkingStatePublisher
            .map(\.matchingRules)
            .removeDuplicates()
            .sink { [weak self] matchingRules in
                self?.matchingRules = matchingRules
                self?.reloadSectionRules()
            }
    }

    var endpointIgnoredFieldCount: Int {
        sectionRules.reduce(0) { count, sectionRule in
            count + sectionRule.fieldRules.filter { $0.state == .ignoredAtEndpoint }.count
        }
    }

    var route: String {
        ReplayEndpointBase(endpoint: endpoint, basePath: baseURL?.basePath ?? "").route
    }

    var hasCustomBaseURL: Bool {
        !(baseURL?.basePath.isEmpty ?? true)
    }

    func applyBaseURL(_ typedText: String) {
        guard let recordedURL = recordedInteraction?.request.url else { return }
        switch ReplayBaseURL.basePath(fromTypedBaseURL: typedText, recordedURL: recordedURL) {
        case .success(let basePath):
            baseURLError = nil
            replayManager.setBasePath(basePath, of: endpoint)
        case .failure(let error):
            baseURLError = error
        }
    }

    func resetBaseURL() {
        baseURLError = nil
        replayManager.setBasePath("", of: endpoint)
    }

    func toggleIgnoredAtEndpoint(_ fieldPattern: String, in section: ReplayMatchingSection) {
        let endpointRule = ignoredFieldAtEndpoint(fieldPattern, in: section)
        if matchingRules.ignoredFields.contains(endpointRule) {
            replayManager.stopIgnoring(endpointRule)
        } else {
            replayManager.ignore(endpointRule)
        }
    }

    func manuallyIgnorableFieldPattern(from typedText: String, in section: ReplayMatchingSection) -> String? {
        guard let fieldPattern = ReplayFieldCatalog.manualFieldPattern(from: typedText, in: section) else { return nil }
        let sectionRule = sectionRules.first { $0.section == section }
        let isAlreadyListed = sectionRule?.fieldRules.contains { $0.fieldPattern == fieldPattern } ?? false
        return isAlreadyListed ? nil : fieldPattern
    }

    func ignoreAtEndpoint(_ fieldPattern: String, in section: ReplayMatchingSection) {
        replayManager.ignore(ignoredFieldAtEndpoint(fieldPattern, in: section))
    }

    private func ignoredFieldAtEndpoint(_ fieldPattern: String, in section: ReplayMatchingSection) -> ReplayIgnoredField {
        ReplayIgnoredField(section: section, fieldPattern: fieldPattern, scope: .endpoint(endpoint))
    }

    private func reloadSectionRules() {
        baseURL = recordedInteraction.flatMap {
            ReplayBaseURL(recordedURL: $0.request.url, basePath: matchingRules.endpointBase(of: endpoint)?.basePath ?? "")
        }
        sectionRules = ReplayEndpointRuleSummary.sections(
            at: endpoint,
            recordedDescription: recordedDescription,
            rules: matchingRules
        )
    }
}
