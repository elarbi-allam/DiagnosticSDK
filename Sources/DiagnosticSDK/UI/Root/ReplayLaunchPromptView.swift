import SwiftUI

struct ReplayLaunchPromptView: View {
    @ObservedObject var viewModel: ReplayLaunchPromptViewModel

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    statusRow
                    if case .passwordRequired(let afterRejection) = viewModel.status {
                        passwordField(afterRejection: afterRejection)
                    }
                    heldRequestsRow
                    explanation
                    actions
                }
                .padding(22)
                .background(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Color(.secondarySystemGroupedBackground))
                )
                .padding(.horizontal, 20)
                .padding(.vertical, 40)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: viewModel.status)
    }

    private var header: some View {
        HStack(spacing: 14) {
            ReplayLaunchRecordingSymbol()
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: "Replay mode is on")
                    .font(.title3.weight(.bold))
                Text(verbatim: "Session “\(viewModel.traceTitle)”")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var statusRow: some View {
        HStack(spacing: 10) {
            switch viewModel.status {
            case .loading:
                DiagnosticPendingIndicator()
                Text(verbatim: "Loading the session…")
            case .passwordRequired:
                Image(systemName: "lock.fill")
                    .foregroundStyle(.orange)
                Text(verbatim: "This session is encrypted. Enter its password to replay it.")
            case .ready:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text(verbatim: "Session ready")
            case .unavailable(let unavailability):
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(unavailability.explanation(traceTitle: viewModel.traceTitle))
            }
        }
        .font(.subheadline.weight(.medium))
        .fixedSize(horizontal: false, vertical: true)
    }

    private func passwordField(afterRejection: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                SecureField(String("Password"), text: $viewModel.password)
                    .textContentType(.password)
                    .submitLabel(.go)
                    .onSubmit(viewModel.unlock)
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color(.tertiarySystemFill))
                    )
                Button(action: viewModel.unlock) {
                    Text(verbatim: "Unlock")
                }
                .buttonStyle(.bordered)
                .disabled(!viewModel.canUnlock)
            }
            if afterRejection {
                Text(verbatim: "Wrong password. Try again.")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.red)
            }
        }
    }

    private var heldRequestsRow: some View {
        Label {
            Text(verbatim: heldRequestsDescription)
        } icon: {
            Image(systemName: "pause.circle.fill")
                .foregroundStyle(.secondary)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    private var heldRequestsDescription: String {
        switch viewModel.heldTaskCount {
        case 0: return "No request is waiting yet"
        case 1: return "1 request is waiting"
        default: return "\(viewModel.heldTaskCount) requests are waiting"
        }
    }

    private var explanation: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: "The app's requests are on hold, so the first ones are replayed instead of reaching the server before the session is ready.")
            Text(verbatim: "Stop the replay before closing the app to launch without this screen. Replay stays on for 24 hours after its last use.")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var actions: some View {
        VStack(spacing: 10) {
            Button(action: viewModel.startWithReplay) {
                Text(verbatim: "Start with replay")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!viewModel.canStartWithReplay)

            Button(action: viewModel.startWithoutReplay) {
                Text(verbatim: "Start without replay")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        .padding(.top, 4)
    }
}

private struct ReplayLaunchRecordingSymbol: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var isPulsing = false

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.red.opacity(0.25))
                .scaleEffect(isPulsing ? 1.35 : 0.85)
                .opacity(isPulsing ? 0 : 1)
            Circle()
                .fill(Color.red)
                .frame(width: 22, height: 22)
        }
        .frame(width: 44, height: 44)
        .accessibilityHidden(true)
        .onAppear {
            guard !reducesMotion else { return }
            withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) {
                isPulsing = true
            }
        }
    }
}

private extension ReplayLaunchUnavailability {
    func explanation(traceTitle: String) -> String {
        switch self {
        case .traceFileDeleted:
            return "“\(traceTitle)” is no longer in History. Start without replay."
        case .traceFileUnreadable:
            return "“\(traceTitle)” can't be read. Start without replay."
        case .traceFileTemporarilyUnreadable:
            return "“\(traceTitle)” can't be read right now. Start without replay."
        }
    }
}
