import SwiftUI

// MARK: - Session header

struct TraceSessionHeaderSection: View {
    let sessionTitle: String
    let sessionId: String
    let startedAt: Date
    let metadata: DiagnosticSessionSnapshot.Metadata
    
    var body: some View {
        Section {
            NavigationLink {
                TraceSessionMetadataDetailView(
                    sessionId: sessionId,
                    startedAt: startedAt,
                    metadata: metadata
                )
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(sessionTitle)
                        .font(.headline)
                    
                    Text(verbatim: "Started \(startedAt.formatted(date: .abbreviated, time: .standard))")
                        .font(.subheadline)
                        .foregroundColor(Color.secondary)
                    
                    Text(sessionId)
                        .font(.caption)
                        .foregroundColor(Color.secondary)
                        .textSelection(.enabled)
                        .lineLimit(1)
                }
            }
            .padding(.vertical, 4)
        }
    }
}

struct TraceSessionMetadataDetailView: View {
    let sessionId: String
    let startedAt: Date
    let metadata: DiagnosticSessionSnapshot.Metadata
    
    var body: some View {
        Form {
            Section(verbatim: "Session") {
                metadataRow("Session ID", sessionId)
                metadataRow("Started", startedAt.formatted(date: .abbreviated, time: .standard))
            }
            
            Section(verbatim: "Environment") {
                metadataRow("App Version", metadata.appVersion)
                metadataRow("Build", metadata.appBuild)
                metadataRow("Bundle ID", metadata.bundleIdentifier)
                metadataRow("OS Version", metadata.osVersion)
                metadataRow("Device", metadata.deviceName)
                metadataRow("Hardware identifier", metadata.deviceModel)
            }
        }
        .navigationBarTitle(verbatim: "Session Details", displayMode: .inline)
    }
    
    private func metadataRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
                .frame(width: 110, alignment: .leading)
            Text(value)
                .font(.body.weight(.medium))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Screen sections & rows

struct TraceScreenSectionHeader: View {
    let screen: DiagnosticSessionSnapshot.Screen
    
    var body: some View {
        HStack(spacing: 8) {
            Text(screen.name)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            
            Spacer(minLength: 12)
            
            Text(verbatim: "\(screen.interactions.count)")
                .font(.caption.weight(.semibold))
                .foregroundColor(Color.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.ultraThinMaterial, in: Capsule())
        }
        .textCase(nil)
    }
}

struct TraceNetworkInteractionRow: View {
    private static let unresolvedOpacity: Double = 0.45
    
    let interaction: DiagnosticSessionSnapshot.Interaction
    var replaySource: ReplayLiveRequestSource?
    var replayedRecordingDate: Date?
    
    private var displayedReplaySource: ReplayLiveRequestSource? {
        replaySource ?? (interaction.isMocked ? .replayed : nil)
    }
    
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                switch interaction.responseAvailability {
                case .received:
                    TraceStatusPill(status: interaction.status)
                case .awaiting:
                    DiagnosticPendingIndicator()
                        .accessibilityLabel(verbatim: "Request in progress")
                case .neverReceived:
                    EmptyView()
                }
                
                ReplayMethodBadge(method: interaction.method)
                
                if let durationMs = interaction.durationMs {
                    let durationSeverity = TraceDurationSeverity(durationMs: durationMs)
                    let formattedDuration = TraceDurationFormatting.formattedDuration(durationMs)
                    Text(formattedDuration)
                        .font(.caption2.weight(durationSeverity == .regular ? .medium : .bold))
                        .foregroundColor(durationSeverity.tint)
                        .accessibilityLabel(durationSeverity.accessibilityLabel(forFormattedDuration: formattedDuration))
                } else {
                    Text(verbatim: "…")
                        .font(.caption2.weight(.medium))
                        .foregroundColor(.secondary)
                }
            }
            .fixedSize(horizontal: true, vertical: false)
            
            VStack(alignment: .leading, spacing: 3) {
                Text(hostAndPath(from: interaction.url))
                    .font(.subheadline)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                
                Text(timeAndResponseSize)
                    .font(.caption2)
                    .foregroundColor(.secondary)

                if let replayedRecordingDate {
                    Label {
                        Text(verbatim: "Recording from \(replayedRecordingDate.formatted(date: .omitted, time: .standard))")
                    } icon: {
                        Image(systemName: "archivebox")
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(ReplayLiveRequestSource.replayed.tint)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            
            if let displayedReplaySource {
                ReplaySourceBadge(source: displayedReplaySource)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: displayedReplaySource)
        .padding(.vertical, 4)
        .opacity(interaction.responseAvailability == .received ? 1 : Self.unresolvedOpacity)
        .animation(.easeInOut(duration: 0.25), value: interaction.responseAvailability)
    }
    
    private var timeAndResponseSize: String {
        let startTime = interaction.startedAt.formatted(date: .omitted, time: .standard)
        guard let responseBodySizeBytes = interaction.responseBodySizeBytes, responseBodySizeBytes > 0 else { return startTime }
        return "\(startTime) · \(CapturedBodyPresentation.formattedByteCount(responseBodySizeBytes))"
    }
    
    private func hostAndPath(from urlString: String) -> String {
        guard let url = URL(string: urlString) else { return urlString }
        let host = url.host ?? urlString
        let path = url.path.isEmpty ? "/" : url.path
        return host + path
    }
    
}

extension TraceDurationSeverity {
    var tint: Color {
        switch self {
        case .regular: return .secondary
        case .slow: return .diagnosticWarningText
        case .verySlow: return .red
        }
    }

    func accessibilityLabel(forFormattedDuration formattedDuration: String) -> String {
        switch self {
        case .regular: return formattedDuration
        case .slow: return "\(formattedDuration), slow"
        case .verySlow: return "\(formattedDuration), very slow"
        }
    }
}

enum HTTPStatusCodeStyle {
    static func tint(of status: Int) -> Color {
        switch status {
        case 200..<300: return .green
        case 300..<400: return .blue
        case 400..<500: return .orange
        default: return .red
        }
    }
}

struct TraceStatusPill: View {
    let status: Int?
    
    var body: some View {
        Text(statusText)
            .font(.caption2.weight(.bold))
            .foregroundColor(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(statusColor, in: Capsule())
            .accessibilityLabel(accessibilityLabelText)
    }
    
    private var statusText: String {
        guard let status else { return TraceValuePlaceholder.unavailable }
        return status == 0 ? "Failed" : "\(status)"
    }
    
    private var statusColor: Color {
        status.map(HTTPStatusCodeStyle.tint(of:)) ?? .gray
    }
    
    private var accessibilityLabelText: String {
        guard let status else { return "No response" }
        return status == 0 ? "Request failed" : "Status \(status)"
    }
}
