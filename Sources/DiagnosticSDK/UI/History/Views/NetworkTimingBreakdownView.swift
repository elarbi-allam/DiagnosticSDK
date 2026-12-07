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
            .sheet(isPresented: $isGuidePresented) {
                NetworkTimingGuideView(breakdown: breakdown)
            }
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
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    thisRequestCard
                    guideSection(title: "Two durations", subtitle: "Why a request can feel slower than the network.") {
                        durationsCard
                    }
                    guideSection(title: "The journey of a request", subtitle: "Each phase in order, with the time it took here.") {
                        phaseTimelineCard
                    }
                    guideSection(title: "Connection", subtitle: "How the response reached your app.") {
                        connectionCard
                    }
                }
                .padding(16)
                .padding(.bottom, 12)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationBarTitle(verbatim: "Reading the timings", displayMode: .inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(verbatim: "Done") { dismiss() }
                        .font(.body.weight(.semibold))
                }
            }
        }
        .navigationViewStyle(StackNavigationViewStyle())
        .replayResizableSheetDetents(opensExpanded: true)
    }

    private var thisRequestCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Label {
                    Text(verbatim: "This request")
                        .font(.subheadline.weight(.semibold))
                } icon: {
                    Image(systemName: breakdown.isMeasuredByIOS ? "waveform.path.ecg" : "clock")
                        .foregroundStyle(Color.accentColor)
                }
                Spacer()
                Text(verbatim: "\(breakdown.networkDurationMs ?? breakdown.appPerceivedDurationMs) ms")
                    .font(.title3.weight(.semibold).monospacedDigit())
            }
            if breakdown.isMeasuredByIOS {
                NetworkTimingPhaseBar(breakdown: breakdown)
            } else {
                NetworkTimingPerceivedBar(breakdown: breakdown)
            }
            ForEach(breakdown.observations, id: \.self) { observation in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "lightbulb.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .frame(width: 18)
                        .padding(.top, 1)
                    Text(verbatim: observation)
                        .font(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.accentColor.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.18), lineWidth: 1)
        )
    }

    private var durationsCard: some View {
        guideCard {
            ForEach(Array(NetworkTimingGuide.durations.enumerated()), id: \.element.id) { index, entry in
                if index > 0 {
                    Divider().padding(.leading, 52)
                }
                HStack(alignment: .top, spacing: 14) {
                    symbolTile(entry.symbolName, tint: index == 0 ? .blue : .gray)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: entry.title)
                            .font(.subheadline.weight(.semibold))
                        if index == 0 {
                            NetworkTimingPhaseSampleBar()
                        } else {
                            NetworkTimingWaitingSampleBar()
                        }
                        Text(verbatim: entry.explanation)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 12)
                .accessibilityElement(children: .combine)
            }
            Divider().padding(.leading, 52)
            HStack(alignment: .top, spacing: 14) {
                symbolTile("clock", tint: .gray)
                Text(verbatim: NetworkTimingGuide.clockNote)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 12)
        }
    }

    private var phaseTimelineCard: some View {
        guideCard {
            ForEach(Array(NetworkTimingPhase.allCases.enumerated()), id: \.element) { index, phase in
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 0) {
                        symbolTile(phase.symbolName, tint: phase.tint)
                        if index < NetworkTimingPhase.allCases.count - 1 {
                            Rectangle()
                                .fill(Color(.separator))
                                .frame(width: 2)
                                .frame(maxHeight: .infinity)
                                .padding(.vertical, 4)
                        }
                    }
                    .frame(width: 38)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(verbatim: "\(index + 1). \(phase.title)")
                                .font(.subheadline.weight(.semibold))
                            Spacer(minLength: 8)
                            if let milliseconds = milliseconds(of: phase) {
                                valueBadge("\(milliseconds) ms", tint: phase.tint)
                            }
                        }
                        Text(verbatim: phase.summary)
                            .font(.footnote)
                            .fixedSize(horizontal: false, vertical: true)
                        Label {
                            Text(verbatim: phase.diagnosticHint)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "lightbulb")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.bottom, index < NetworkTimingPhase.allCases.count - 1 ? 18 : 0)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, index == 0 ? 14 : 0)
                .padding(.bottom, index == NetworkTimingPhase.allCases.count - 1 ? 14 : 0)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var connectionCard: some View {
        guideCard {
            ForEach(Array(NetworkTimingGuide.connectionFacts.enumerated()), id: \.element.id) { index, entry in
                if index > 0 {
                    Divider().padding(.leading, 52)
                }
                HStack(alignment: .top, spacing: 14) {
                    symbolTile(entry.symbolName, tint: .secondary)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(verbatim: entry.title)
                                .font(.subheadline.weight(.semibold))
                            Spacer(minLength: 8)
                            if let value = connectionValue(of: entry) {
                                valueBadge(value, tint: .accentColor)
                            }
                        }
                        Text(verbatim: entry.explanation)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 12)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func guideSection<Content: View>(title: String, subtitle: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: subtitle)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 4)
            content()
        }
    }

    private func guideCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(.horizontal, 16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    private func symbolTile(_ symbolName: String, tint: Color) -> some View {
        Image(systemName: symbolName)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 38, height: 38)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(tint.opacity(0.14))
            )
            .accessibilityHidden(true)
    }

    private func valueBadge(_ value: String, tint: Color) -> some View {
        Text(verbatim: value)
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(tint.opacity(0.14)))
    }

    private func milliseconds(of phase: NetworkTimingPhase) -> Int? {
        breakdown.phaseDurations.first { $0.phase == phase }?.milliseconds
    }

    private func connectionValue(of entry: NetworkTimingGuideEntry) -> String? {
        breakdown.connectionRows.first { $0.title == entry.title }?.value
    }
}

private struct NetworkTimingPhaseSampleBar: View {
    var body: some View {
        HStack(spacing: 2) {
            ForEach(NetworkTimingPhase.allCases) { phase in
                Capsule()
                    .fill(phase.tint)
                    .frame(maxWidth: phase == .serverWait ? .infinity : 22)
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

private struct NetworkTimingWaitingSampleBar: View {
    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                Rectangle()
                    .fill(Color(.systemGray3))
                    .frame(width: geometry.size.width * 0.75)
                DiagonalStripes()
                    .stroke(Color(.systemGray), lineWidth: 1.5)
                    .background(Color(.systemGray5))
                    .clipped()
            }
        }
        .frame(height: 8)
        .clipShape(Capsule())
        .accessibilityHidden(true)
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
