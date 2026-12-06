import SwiftUI

struct NetworkTimingBreakdownView: View {
    let breakdown: NetworkTimingBreakdown
    @State private var isGuidePresented = false

    var body: some View {
        Section {
            if let networkDurationMs = breakdown.networkDurationMs {
                VStack(alignment: .leading, spacing: 8) {
                    durationHeader(title: "Network", subtitle: "measured by iOS", milliseconds: networkDurationMs)
                    NetworkTimingPhaseBar(breakdown: breakdown)
                }
                .padding(.vertical, 6)
            }
            VStack(alignment: .leading, spacing: 8) {
                durationHeader(title: "Felt by your app", subtitle: "from resume() to your code", milliseconds: breakdown.appPerceivedDurationMs)
                NetworkTimingPerceivedBar(breakdown: breakdown)
                if let waitingDurationMs = breakdown.waitingDurationMs {
                    Text(verbatim: "Striped: \(waitingDurationMs) ms waited before leaving or before reaching your code.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 6)
        } header: {
            HStack {
                Text(verbatim: breakdown.isMeasuredByIOS ? "Timing" : "Timing · Clock")
                Spacer()
                Button {
                    isGuidePresented = true
                } label: {
                    Image(systemName: "questionmark.circle")
                        .font(.body)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(Text(verbatim: "What do these timings mean?"))
                .sheet(isPresented: $isGuidePresented) {
                    NetworkTimingGuideView(breakdown: breakdown)
                }
            }
        }

        if !breakdown.observations.isEmpty {
            Section(verbatim: "What it means here") {
                ForEach(breakdown.observations, id: \.self) { observation in
                    Label {
                        Text(verbatim: observation)
                            .font(.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "lightbulb")
                            .foregroundStyle(.orange)
                    }
                }
            }
        }

        if !breakdown.phaseDurations.isEmpty {
            Section(verbatim: "Phases") {
                ForEach(breakdown.phaseDurations) { phaseDuration in
                    HStack(spacing: 10) {
                        Circle()
                            .fill(phaseDuration.phase.tint)
                            .frame(width: 10, height: 10)
                            .accessibilityHidden(true)
                        Text(verbatim: phaseDuration.phase.title)
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(verbatim: "\(phaseDuration.milliseconds) ms")
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }

        Section(verbatim: "Connection") {
            ForEach(breakdown.connectionRows) { row in
                HStack {
                    Text(verbatim: row.title)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(verbatim: row.value)
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func durationHeader(title: String, subtitle: String, milliseconds: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.subheadline.weight(.semibold))
                Text(verbatim: subtitle)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text(verbatim: "\(milliseconds) ms")
                .font(.headline.monospacedDigit())
        }
        .accessibilityElement(children: .combine)
    }
}

private struct NetworkTimingPhaseBar: View {
    let breakdown: NetworkTimingBreakdown

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                ForEach(breakdown.phaseDurations) { phaseDuration in
                    Rectangle()
                        .fill(phaseDuration.phase.tint)
                        .frame(width: geometry.size.width * breakdown.share(ofMilliseconds: phaseDuration.milliseconds))
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 14)
        .background(Color(.tertiarySystemFill))
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .accessibilityHidden(true)
    }
}

private struct NetworkTimingPerceivedBar: View {
    let breakdown: NetworkTimingBreakdown

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                Rectangle()
                    .fill(Color(.systemGray3))
                    .frame(width: geometry.size.width * breakdown.share(ofMilliseconds: breakdown.networkDurationMs ?? breakdown.appPerceivedDurationMs))
                if let waitingDurationMs = breakdown.waitingDurationMs {
                    DiagonalStripes()
                        .stroke(Color(.systemGray), lineWidth: 1.5)
                        .background(Color(.systemGray5))
                        .clipped()
                        .frame(width: geometry.size.width * breakdown.share(ofMilliseconds: waitingDurationMs))
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: 14)
        .background(Color(.tertiarySystemFill))
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .accessibilityHidden(true)
    }
}

private struct DiagonalStripes: Shape {
    let spacing: CGFloat = 6

    func path(in rect: CGRect) -> Path {
        var path = Path()
        var startX = rect.minX - rect.height
        while startX < rect.maxX {
            path.move(to: CGPoint(x: startX, y: rect.maxY))
            path.addLine(to: CGPoint(x: startX + rect.height, y: rect.minY))
            startX += spacing
        }
        return path
    }
}

struct NetworkTimingGuideView: View {
    let breakdown: NetworkTimingBreakdown
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                if !breakdown.observations.isEmpty {
                    Section(verbatim: "This request") {
                        ForEach(breakdown.observations, id: \.self) { observation in
                            Text(verbatim: observation)
                                .font(.footnote)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                Section(verbatim: "Two durations") {
                    ForEach(NetworkTimingGuide.durations) { entry in
                        guideRow(title: entry.title, explanation: entry.explanation, tint: nil)
                    }
                }
                Section(verbatim: "Phases, in order") {
                    ForEach(NetworkTimingPhase.allCases) { phase in
                        guideRow(title: phase.title, explanation: phase.explanation, tint: phase.tint)
                    }
                }
                Section(verbatim: "Connection") {
                    ForEach(NetworkTimingGuide.connectionFacts) { entry in
                        guideRow(title: entry.title, explanation: entry.explanation, tint: nil)
                    }
                }
            }
            .listStyle(InsetGroupedListStyle())
            .navigationBarTitle(verbatim: "Reading the timings", displayMode: .inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(verbatim: "Done") { dismiss() }
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .replayResizableSheetDetents()
    }

    private func guideRow(title: String, explanation: String, tint: Color?) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if let tint {
                Circle()
                    .fill(tint)
                    .frame(width: 10, height: 10)
                    .padding(.top, 5)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: title)
                    .font(.subheadline.weight(.semibold))
                Text(verbatim: explanation)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }
}

private extension NetworkTimingPhase {
    var tint: Color {
        switch self {
        case .domainLookup: return .indigo
        case .connection: return .blue
        case .secureConnection: return .cyan
        case .requestSend: return .teal
        case .serverWait: return .orange
        case .download: return .green
        }
    }
}
