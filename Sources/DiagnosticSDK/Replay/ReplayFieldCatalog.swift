import Foundation

struct ReplayFieldOccurrence: Identifiable, Equatable {
    let fieldPattern: String
    let sampleValue: String
    let occurrenceCount: Int

    var id: String { fieldPattern }
}

enum ReplayFieldCatalog {
    static func manualFieldPattern(from typedText: String, in section: ReplayMatchingSection) -> String? {
        let trimmedText = typedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty, !trimmedText.contains(where: \.isWhitespace) else { return nil }
        let fieldPattern = ReplayRequestDescription.fieldPattern(of: trimmedText)
        return section == .headers ? fieldPattern.lowercased() : fieldPattern
    }

    static func manualFieldPattern(
        from typedText: String,
        in section: ReplayMatchingSection,
        excluding listedOccurrences: [ReplayFieldOccurrence]
    ) -> String? {
        guard let fieldPattern = manualFieldPattern(from: typedText, in: section) else { return nil }
        return listedOccurrences.contains { $0.fieldPattern == fieldPattern } ? nil : fieldPattern
    }

    static func occurrences(
        in section: ReplayMatchingSection,
        of candidates: [ReplayCandidate],
        including ignoredFieldPatterns: Set<String>
    ) -> [ReplayFieldOccurrence] {
        var sampleValuesByPattern: [String: String] = [:]
        var occurrenceCountsByPattern: [String: Int] = [:]

        for candidate in candidates {
            for (fieldKey, fieldValue) in candidate.description.fields(in: section) ?? [:] {
                let fieldPattern = ReplayRequestDescription.fieldPattern(of: fieldKey)
                occurrenceCountsByPattern[fieldPattern, default: 0] += 1
                if sampleValuesByPattern[fieldPattern] == nil {
                    sampleValuesByPattern[fieldPattern] = fieldValue
                }
            }
        }

        return Set(occurrenceCountsByPattern.keys).union(ignoredFieldPatterns)
            .map { fieldPattern in
                ReplayFieldOccurrence(
                    fieldPattern: fieldPattern,
                    sampleValue: sampleValuesByPattern[fieldPattern] ?? "",
                    occurrenceCount: occurrenceCountsByPattern[fieldPattern] ?? 0
                )
            }
            .sorted { ($0.occurrenceCount, $1.fieldPattern) > ($1.occurrenceCount, $0.fieldPattern) }
    }
}
