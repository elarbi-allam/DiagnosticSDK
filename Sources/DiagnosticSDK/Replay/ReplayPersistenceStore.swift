import Foundation

struct ReplayPersistenceStore {
    private static let matchingRulesDefaultsKey = "com.diagnosticsdk.replay.matchingRules.v2"
    private static let matchingRulesByTraceFileNameDefaultsKey = "com.diagnosticsdk.replay.matchingRulesByTraceFileName.v2"
    private static let activeTraceFileNameDefaultsKey = "com.diagnosticsdk.replay.activeTraceFileName"
    private static let lastReplayUseDateDefaultsKey = "com.diagnosticsdk.replay.lastReplayUseDate"
    private static let disabledInteractionIDsByTraceFileNameDefaultsKey = "com.diagnosticsdk.replay.disabledInteractionIDsByTraceFileName"

    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    func matchingRules(forTraceFileName traceFileName: String?) -> ReplayMatchingRules {
        let traceRules = traceFileName.flatMap { matchingRulesDataByTraceFileName[$0] }.flatMap(Self.decodedMatchingRules)
        return traceRules ?? userDefaults.data(forKey: Self.matchingRulesDefaultsKey).flatMap(Self.decodedMatchingRules) ?? .default
    }

    func setMatchingRules(_ matchingRules: ReplayMatchingRules, forTraceFileName traceFileName: String?) {
        let encodedRules = try? JSONEncoder().encode(matchingRules)
        guard let traceFileName else {
            userDefaults.set(encodedRules, forKey: Self.matchingRulesDefaultsKey)
            return
        }
        var storedRulesByTraceFileName = matchingRulesDataByTraceFileName
        storedRulesByTraceFileName[traceFileName] = encodedRules
        userDefaults.set(storedRulesByTraceFileName, forKey: Self.matchingRulesByTraceFileNameDefaultsKey)
    }

    var activeTraceFileName: String? {
        get { userDefaults.string(forKey: Self.activeTraceFileNameDefaultsKey) }
        nonmutating set { userDefaults.set(newValue, forKey: Self.activeTraceFileNameDefaultsKey) }
    }

    var lastReplayUseDate: Date? {
        get { userDefaults.object(forKey: Self.lastReplayUseDateDefaultsKey) as? Date }
        nonmutating set { userDefaults.set(newValue, forKey: Self.lastReplayUseDateDefaultsKey) }
    }

    func disabledInteractionIDs(forTraceFileName traceFileName: String) -> Set<String> {
        Set(disabledInteractionIDsByTraceFileName[traceFileName] ?? [])
    }

    func setDisabledInteractionIDs(_ disabledInteractionIDs: Set<String>, forTraceFileName traceFileName: String) {
        var storedIDsByTraceFileName = disabledInteractionIDsByTraceFileName
        storedIDsByTraceFileName[traceFileName] = disabledInteractionIDs.isEmpty ? nil : disabledInteractionIDs.sorted()
        userDefaults.set(storedIDsByTraceFileName, forKey: Self.disabledInteractionIDsByTraceFileNameDefaultsKey)
    }

    func forgetReplaySettings(ofTraceFileName traceFileName: String) {
        setDisabledInteractionIDs([], forTraceFileName: traceFileName)
        var storedRulesByTraceFileName = matchingRulesDataByTraceFileName
        storedRulesByTraceFileName[traceFileName] = nil
        userDefaults.set(storedRulesByTraceFileName, forKey: Self.matchingRulesByTraceFileNameDefaultsKey)
    }

    private var matchingRulesDataByTraceFileName: [String: Data] {
        userDefaults.dictionary(forKey: Self.matchingRulesByTraceFileNameDefaultsKey) as? [String: Data] ?? [:]
    }

    private var disabledInteractionIDsByTraceFileName: [String: [String]] {
        userDefaults.dictionary(forKey: Self.disabledInteractionIDsByTraceFileNameDefaultsKey) as? [String: [String]] ?? [:]
    }

    private static func decodedMatchingRules(from data: Data) -> ReplayMatchingRules? {
        try? JSONDecoder().decode(ReplayMatchingRules.self, from: data)
    }
}
