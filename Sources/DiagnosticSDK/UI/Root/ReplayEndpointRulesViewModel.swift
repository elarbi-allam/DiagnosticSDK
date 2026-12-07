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

enum ReplayEndpointRulesTab: Hashable {
    case path
    case section(ReplayMatchingSection)

    var title: String {
        switch self {
        case .path: return "Path"
        case .section(let section): return section.title
        }
    }
}

@MainActor
final class ReplayEndpointRulesViewModel: ObservableObject {
    @Published private(set) var sectionRules: [ReplayEndpointSectionRules] = []
    @Published private(set) var recordedPath: ReplayRecordedPath?
    @Published var selectedTab: ReplayEndpointRulesTab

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
        self.selectedTab = target.recordedInteraction == nil ? .section(.query) : .path
        reloadSectionRules()

        stateCancellable = replayManager.replayNetworkingStatePublisher
            .map(\.matchingRules)
            .removeDuplicates()
            .sink { [weak self] matchingRules in
                self?.matchingRules = matchingRules
                self?.reloadSectionRules()
            }
    }

    var availableTabs: [ReplayEndpointRulesTab] {
        let pathTabs: [ReplayEndpointRulesTab] = recordedPath == nil ? [] : [.path]
        return pathTabs + sectionRules.map { .section($0.section) }
    }

    var selectedSectionRule: ReplayEndpointSectionRules? {
        guard case .section(let section) = selectedTab else { return nil }
        return sectionRules.first { $0.section == section }
    }

    var endpointIgnoredFieldCount: Int {
        sectionRules.reduce(0) { count, sectionRule in
            count + sectionRule.fieldRules.filter { $0.state == .ignoredAtEndpoint }.count
        }
    }

    func addNextSegmentToBase() {
        guard let recordedPath, recordedPath.segmentAddableToBase != nil else { return }
        compareFromSegment(at: recordedPath.comparedSegmentStartIndex + 1)
    }

    func removeLastSegmentFromBase() {
        guard let recordedPath, recordedPath.segmentRemovableFromBase != nil else { return }
        compareFromSegment(at: recordedPath.comparedSegmentStartIndex - 1)
    }

    private func compareFromSegment(at segmentIndex: Int) {
        guard let recordedPath else { return }
        replayManager.setBasePath(recordedPath.basePath(comparingFromSegmentAt: segmentIndex), of: endpoint)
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
        recordedPath = recordedInteraction.flatMap {
            ReplayRecordedPath(recordedURL: $0.request.url, basePath: matchingRules.endpointBase(of: endpoint)?.basePath ?? "")
        }
        sectionRules = ReplayEndpointRuleSummary.sections(
            at: endpoint,
            recordedDescription: recordedDescription,
            rules: matchingRules
        )
    }
}
