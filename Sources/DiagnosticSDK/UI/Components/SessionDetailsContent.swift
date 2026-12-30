import Foundation

struct SessionDetailsContent {

    struct Row: Identifiable {
        let title: String
        let value: String

        var id: String { title }

        init(_ title: String, _ value: String) {
            self.title = title
            self.value = value.isEmpty ? TraceMetadata.unavailableValue : value
        }
    }

    struct Group: Identifiable {
        let title: String
        let rows: [Row]

        var id: String { title }
    }

    let groups: [Group]

    init(snapshot: DiagnosticSessionSnapshot) {
        let metadata = snapshot.metadata
        let interactions = snapshot.screens.flatMap(\.interactions)
        groups = [
            Group(title: "Session", rows: [
                Row("Session ID", snapshot.sessionId),
                Row("Started", snapshot.startedAt.formatted(date: .abbreviated, time: .standard)),
                Row("Duration", Self.durationText(from: snapshot.startedAt, to: interactions)),
                Row("Requests", "\(interactions.count)")
            ]),
            Group(title: "Application", rows: [
                Row("Name", metadata.appName),
                Row("Version", metadata.appVersion),
                Row("Build", metadata.appBuild),
                Row("Bundle ID", metadata.bundleIdentifier)
            ]),
            Group(title: "Environment", rows: [
                Row("Name", metadata.environmentName),
                Row("Configuration", metadata.buildConfiguration)
            ]),
            Group(title: "Device", rows: [
                Row("Model", metadata.deviceName),
                Row("Identifier", metadata.deviceModel),
                Row("iOS Version", metadata.osVersion),
                Row("Language", metadata.language),
                Row("Time Zone", metadata.timeZone)
            ]),
            Group(title: "DiagnosticSDK", rows: [
                Row("Recorded with", metadata.sdkVersion)
            ])
        ]
    }

    private static func durationText(from startDate: Date, to interactions: [DiagnosticSessionSnapshot.Interaction]) -> String {
        let lastActivityDate = interactions
            .map { $0.startedAt.addingTimeInterval(Double($0.durationMs ?? 0) / 1_000) }
            .max()
        guard let lastActivityDate, lastActivityDate >= startDate else { return TraceMetadata.unavailableValue }
        let formatter = DateComponentsFormatter()
        formatter.calendar = englishCalendar
        formatter.allowedUnits = [.hour, .minute, .second]
        formatter.unitsStyle = .abbreviated
        return formatter.string(from: lastActivityDate.timeIntervalSince(startDate)) ?? TraceMetadata.unavailableValue
    }

    private static let englishCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }()
}
