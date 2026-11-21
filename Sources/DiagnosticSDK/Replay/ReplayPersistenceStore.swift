import Foundation

struct ReplayPersistenceStore {
    private static let matchingRulesDefaultsKey = "com.diagnosticsdk.replay.matchingRules"
    private static let activeTraceFileNameDefaultsKey = "com.diagnosticsdk.replay.activeTraceFileName"

    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    var matchingRules: ReplayMatchingRules {
        get {
            userDefaults.data(forKey: Self.matchingRulesDefaultsKey)
                .flatMap { try? JSONDecoder().decode(ReplayMatchingRules.self, from: $0) }
                ?? .default
        }
        nonmutating set {
            userDefaults.set(try? JSONEncoder().encode(newValue), forKey: Self.matchingRulesDefaultsKey)
        }
    }

    var activeTraceFileName: String? {
        get { userDefaults.string(forKey: Self.activeTraceFileNameDefaultsKey) }
        nonmutating set { userDefaults.set(newValue, forKey: Self.activeTraceFileNameDefaultsKey) }
    }
}
