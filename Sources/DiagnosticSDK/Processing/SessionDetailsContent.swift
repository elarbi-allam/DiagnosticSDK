import Foundation

enum SessionDetailsRole: String, CaseIterable {
    case session = "Session"
    case application = "Application"
    case environment = "Environment"
    case device = "Device"
    case sdk = "DiagnosticSDK"
}

struct SessionDetailsContent {

    struct Row: Identifiable {
        let title: String
        let value: String
        let isIdentifier: Bool

        var id: String { title }
        var isMissing: Bool { value == TraceMetadata.unavailableValue }

        init(_ title: String, _ value: String, isIdentifier: Bool = false) {
            self.title = title
            self.value = value.isEmpty ? TraceMetadata.unavailableValue : value
            self.isIdentifier = isIdentifier
        }
    }

    struct Group: Identifiable {
        let role: SessionDetailsRole
        let rows: [Row]

        var id: SessionDetailsRole { role }
    }

    let groups: [Group]
    let headline: String

    init(
        sessionId: String,
        startedAtText: String,
        startedAt: Date,
        lastActivityDate: Date?,
        requestCount: Int,
        metadata: DiagnosticSessionSnapshot.Metadata
    ) {
        let environmentNameRow = Row("Name", metadata.environmentName)
        groups = [
            Group(role: .session, rows: [
                Row("Session ID", sessionId, isIdentifier: true),
                Row("Started", startedAtText),
                Row("Duration", Self.durationText(from: startedAt, to: lastActivityDate)),
                Row("Requests", "\(requestCount)")
            ]),
            Group(role: .application, rows: [
                Row("Name", metadata.appName),
                Row("Version", metadata.appVersion),
                Row("Build", metadata.appBuild),
                Row("Bundle ID", metadata.bundleIdentifier, isIdentifier: true)
            ]),
            Group(role: .environment, rows: (environmentNameRow.isMissing ? [] : [environmentNameRow]) + [
                Row("Configuration", metadata.buildConfiguration)
            ]),
            Group(role: .device, rows: [
                Row("Model", metadata.deviceName),
                Row("Identifier", metadata.deviceModel),
                Row("iOS Version", metadata.osVersion),
                Row("Language", metadata.language),
                Row("Time Zone", metadata.timeZone)
            ]),
            Group(role: .sdk, rows: [
                Row("Recorded with", metadata.sdkVersion)
            ])
        ]
        headline = [
            (prefix: "", value: metadata.appName),
            (prefix: "Version ", value: metadata.appVersion),
            (prefix: "", value: metadata.environmentName),
            (prefix: "", value: metadata.deviceName),
            (prefix: "iOS ", value: metadata.osVersion)
        ]
        .filter { !$0.value.isEmpty && $0.value != TraceMetadata.unavailableValue }
        .map { $0.prefix + $0.value }
        .joined(separator: " · ")
    }

    var plainText: String {
        groups
            .map { group in
                ([group.role.rawValue] + group.rows.map { "\($0.title): \($0.value)" }).joined(separator: "\n")
            }
            .joined(separator: "\n\n")
    }

    private static func durationText(from startDate: Date, to lastActivityDate: Date?) -> String {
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

extension SessionDetailsContent {
    init(snapshot: DiagnosticSessionSnapshot) {
        let interactions = snapshot.screens.flatMap(\.interactions)
        self.init(
            sessionId: snapshot.sessionId,
            startedAtText: snapshot.startedAt.formatted(date: .abbreviated, time: .standard),
            startedAt: snapshot.startedAt,
            lastActivityDate: interactions.map { Self.endDate(startedAt: $0.startedAt, durationMs: $0.durationMs) }.max(),
            requestCount: interactions.count,
            metadata: snapshot.metadata
        )
    }

    init(session: SessionTrace) {
        let interactions = session.screens.flatMap(\.networkInteractions)
        self.init(
            sessionId: session.sessionId,
            startedAtText: SessionReportDateFormatting.dateTimeText(of: session.startedAt),
            startedAt: session.startedAt,
            lastActivityDate: interactions.map { Self.endDate(startedAt: $0.startedAt, durationMs: $0.durationMs) }.max(),
            requestCount: interactions.count,
            metadata: DiagnosticSessionSnapshot.Metadata(traceMetadata: session.metadata)
        )
    }

    private static func endDate(startedAt: Date, durationMs: Int?) -> Date {
        startedAt.addingTimeInterval(Double(durationMs ?? 0) / 1_000)
    }
}
