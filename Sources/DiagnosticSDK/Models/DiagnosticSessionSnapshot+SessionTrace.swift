import Foundation

extension DiagnosticSessionSnapshot {
    /// Builds a UI snapshot from a decoded `SessionTrace` (same shape as live `makeSnapshot()`).
    init(sessionTrace: SessionTrace) {
        let screens: [Screen] = sessionTrace.screens.map { screen in
            Screen(
                id: screen.id,
                name: screen.name,
                enteredAt: screen.enteredAt,
                exitedAt: screen.exitedAt,
                interactions: screen.networkInteractions.map { Interaction(interaction: $0, isMocked: false, captureSource: .archivedTrace) }
            )
        }
        self.init(
            sessionId: sessionTrace.sessionId,
            startedAt: sessionTrace.startedAt,
            metadata: Metadata(traceMetadata: sessionTrace.metadata),
            screens: screens
        )
    }
}

extension DiagnosticSessionSnapshot.Interaction {
    init(interaction: NetworkInteraction, isMocked: Bool, captureSource: TraceCaptureSource) {
        let responseAvailability = ResponseAvailability(response: interaction.response, captureSource: captureSource)
        self.init(
            id: interaction.id,
            startedAt: interaction.startedAt,
            durationMs: interaction.durationMs,
            method: interaction.request.method,
            url: interaction.request.url,
            status: responseAvailability == .received ? interaction.response?.status : nil,
            responseBodySizeBytes: responseAvailability == .received ? interaction.response?.bodySizeBytes : nil,
            isMocked: isMocked,
            responseAvailability: responseAvailability
        )
    }
}

extension DiagnosticSessionSnapshot.Metadata {
    init(traceMetadata: TraceMetadata) {
        self.init(
            appName: traceMetadata.appName ?? TraceMetadata.unavailableValue,
            appVersion: traceMetadata.appVersion,
            appBuild: traceMetadata.appBuild ?? TraceMetadata.unavailableValue,
            bundleIdentifier: traceMetadata.bundleIdentifier ?? TraceMetadata.unavailableValue,
            osVersion: traceMetadata.osVersion,
            deviceModel: traceMetadata.deviceModel,
            deviceName: DeviceModelCatalog.displayName(
                forHardwareIdentifier: traceMetadata.deviceModel,
                isSimulator: traceMetadata.isSimulator ?? false
            ),
            language: traceMetadata.language ?? TraceMetadata.unavailableValue,
            timeZone: traceMetadata.timeZone ?? TraceMetadata.unavailableValue,
            buildConfiguration: traceMetadata.buildConfiguration ?? TraceMetadata.unavailableValue,
            environmentName: traceMetadata.environmentName ?? TraceMetadata.unavailableValue,
            sdkVersion: traceMetadata.sdkVersion ?? TraceMetadata.unavailableValue
        )
    }
}

extension DiagnosticSessionSnapshot {
    static let empty = DiagnosticSessionSnapshot(
        sessionId: "",
        startedAt: Date(timeIntervalSince1970: 0),
        metadata: Metadata(
            appName: "",
            appVersion: "",
            appBuild: "",
            bundleIdentifier: "",
            osVersion: "",
            deviceModel: "",
            deviceName: "",
            language: "",
            timeZone: "",
            buildConfiguration: "",
            environmentName: "",
            sdkVersion: ""
        ),
        screens: []
    )

    func keepingInteractions(startedFrom cutoffDate: Date) -> DiagnosticSessionSnapshot {
        DiagnosticSessionSnapshot(
            sessionId: sessionId,
            startedAt: startedAt,
            metadata: metadata,
            screens: screens.compactMap { screen in
                let keptInteractions = screen.interactions.filter { $0.startedAt >= cutoffDate }
                guard !keptInteractions.isEmpty else { return nil }
                return Screen(
                    id: screen.id,
                    name: screen.name,
                    enteredAt: screen.enteredAt,
                    exitedAt: screen.exitedAt,
                    interactions: keptInteractions
                )
            },
            discardedBodyCount: discardedBodyCount
        )
    }
}

enum TraceDurationSeverity: Equatable {
    case regular
    case slow
    case verySlow

    private static let slowThresholdMs = 1_000
    private static let verySlowThresholdMs = 3_000

    init(durationMs: Int) {
        switch durationMs {
        case Self.verySlowThresholdMs...: self = .verySlow
        case Self.slowThresholdMs...: self = .slow
        default: self = .regular
        }
    }
}

enum TraceDurationFormatting {
    static func formattedDuration(_ durationMs: Int) -> String {
        guard durationMs >= 1_000 else { return "\(durationMs) ms" }
        return String(format: "%.1f s", locale: Locale(identifier: "en_US_POSIX"), Double(durationMs) / 1_000)
    }
}
