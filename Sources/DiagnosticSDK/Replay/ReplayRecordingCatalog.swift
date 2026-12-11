import Foundation

struct ReplayRecordingEntry {
    let interaction: NetworkInteraction
    let endpoint: ReplayEndpoint
    let displayName: String
    let displayPath: String
    let groupIndex: Int
    let isEquivalentToPreviousEntry: Bool
}

enum ReplayRecordingCatalog {
    private static let minimumHexadecimalIdentifierLength = 16

    static func entries(
        of interactions: [NetworkInteraction],
        rules: ReplayMatchingRules,
        describedBy recordedDescription: (NetworkInteraction) -> ReplayRequestDescription? = { ReplayRequestDescription(recordedRequest: $0.request) }
    ) -> [ReplayRecordingEntry] {
        let describedInteractions = interactions
            .sorted { $0.startedAt < $1.startedAt }
            .map { interaction in
                let description = recordedDescription(interaction)
                return DescribedInteraction(
                    interaction: interaction,
                    endpoint: description?.endpoint ?? ReplayEndpoint(method: interaction.request.method, path: ""),
                    matchingSignature: description.map { ReplayRequestComparator.matchingSignature(of: $0, rules: rules) } ?? []
                )
            }

        let groups = orderedGroups(of: describedInteractions)
        let baseNames = distinctBaseNames(of: groups)
        return zip(groups, baseNames).enumerated().flatMap { groupIndex, groupAndBaseName in
            entries(of: groupAndBaseName.0, baseName: groupAndBaseName.1, groupIndex: groupIndex)
        }
    }

    static func displayBaseName(of endpoint: ReplayEndpoint, host: String?) -> String {
        let pathSegments = endpoint.path.split(separator: "/").map(String.init)
        return pathSegments.last { !isIdentifier($0) } ?? pathSegments.last ?? host ?? endpoint.path
    }

    static func displayPath(of endpoint: ReplayEndpoint) -> String {
        let pathSegments = endpoint.path.split(separator: "/").map(String.init)
        guard let lastSegment = pathSegments.last, !isIdentifier(lastSegment) else { return endpoint.path }
        let parentSegments = pathSegments.dropLast()
        return parentSegments.isEmpty ? "/" : "/" + parentSegments.joined(separator: "/") + "/"
    }

    private static func qualifiedDisplayBaseName(of endpoint: ReplayEndpoint, host: String?) -> String {
        let baseName = displayBaseName(of: endpoint, host: host)
        let meaningfulSegments = endpoint.path.split(separator: "/").map(String.init).filter { !isIdentifier($0) }
        guard
            let baseNameIndex = meaningfulSegments.lastIndex(of: baseName),
            baseNameIndex > meaningfulSegments.startIndex
        else {
            return baseName
        }
        return "\(meaningfulSegments[baseNameIndex - 1]) › \(baseName)"
    }

    private static func distinctBaseNames(of groups: [[DescribedInteraction]]) -> [String] {
        let groupEndpointsAndHosts = groups.compactMap { group in
            group.first.map { ($0.endpoint, URL(string: $0.interaction.request.url)?.host) }
        }
        let baseNames = groupEndpointsAndHosts.map { displayBaseName(of: $0.0, host: $0.1) }
        let groupCountsByBaseName = Dictionary(baseNames.map { ($0, 1) }, uniquingKeysWith: +)
        return zip(groupEndpointsAndHosts, baseNames).map { endpointAndHost, baseName in
            (groupCountsByBaseName[baseName] ?? 0) > 1
                ? qualifiedDisplayBaseName(of: endpointAndHost.0, host: endpointAndHost.1)
                : baseName
        }
    }

    private static func entries(of group: [DescribedInteraction], baseName: String, groupIndex: Int) -> [ReplayRecordingEntry] {
        let ordinalsByInteractionID = Dictionary(
            group.enumerated().map { ($0.element.interaction.id, $0.offset + 1) },
            uniquingKeysWith: { firstOrdinal, _ in firstOrdinal }
        )
        let clusteredGroup = orderedClusters(of: group).flatMap { $0 }

        return clusteredGroup.enumerated().map { position, describedInteraction in
            let ordinal = ordinalsByInteractionID[describedInteraction.interaction.id] ?? position + 1
            return ReplayRecordingEntry(
                interaction: describedInteraction.interaction,
                endpoint: describedInteraction.endpoint,
                displayName: group.count > 1 ? "\(baseName) \(ordinal)" : baseName,
                displayPath: displayPath(of: describedInteraction.endpoint),
                groupIndex: groupIndex,
                isEquivalentToPreviousEntry: position > 0
                    && clusteredGroup[position - 1].matchingSignature == describedInteraction.matchingSignature
            )
        }
    }

    private static func orderedGroups(of describedInteractions: [DescribedInteraction]) -> [[DescribedInteraction]] {
        orderedPartition(of: describedInteractions, by: \.endpoint)
    }

    private static func orderedClusters(of group: [DescribedInteraction]) -> [[DescribedInteraction]] {
        orderedPartition(of: group, by: \.matchingSignature)
    }

    private static func orderedPartition<Key: Hashable>(
        of describedInteractions: [DescribedInteraction],
        by key: KeyPath<DescribedInteraction, Key>
    ) -> [[DescribedInteraction]] {
        var keysInAppearanceOrder: [Key] = []
        var membersByKey: [Key: [DescribedInteraction]] = [:]
        for describedInteraction in describedInteractions {
            let partitionKey = describedInteraction[keyPath: key]
            if membersByKey[partitionKey] == nil {
                keysInAppearanceOrder.append(partitionKey)
            }
            membersByKey[partitionKey, default: []].append(describedInteraction)
        }
        return keysInAppearanceOrder.compactMap { membersByKey[$0] }
    }

    private static func isIdentifier(_ pathSegment: String) -> Bool {
        if Int(pathSegment) != nil || UUID(uuidString: pathSegment) != nil {
            return true
        }
        return pathSegment.count >= minimumHexadecimalIdentifierLength
            && pathSegment.allSatisfy(\.isHexDigit)
    }
}

private struct DescribedInteraction {
    let interaction: NetworkInteraction
    let endpoint: ReplayEndpoint
    let matchingSignature: [String]
}
