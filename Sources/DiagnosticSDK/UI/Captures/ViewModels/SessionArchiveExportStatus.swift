struct SessionArchiveExportStatus: Equatable {
    let message: String
    let completedFraction: Double

    init(steps: [SessionArchiveStep], completedStepCount: Int) {
        completedFraction = steps.isEmpty ? 1 : min(Double(completedStepCount) / Double(steps.count), 1)
        message = steps.dropFirst(completedStepCount).first?.message ?? "Finishing…"
    }
}

private extension SessionArchiveStep {
    var message: String {
        switch self {
        case .preparingSession: return "Preparing the session…"
        case .writingDocument(.sessionFile): return "Writing the session file…"
        case .writingDocument(.htmlReport): return "Writing the HTML report…"
        case .writingDocument(.textReport): return "Writing the text report…"
        case .writingDocument(.encryptedSession): return "Encrypting the session…"
        case .addingScreenshot(let number, let count): return "Adding screenshot \(number) of \(count)…"
        case .savingToHistory: return "Finishing…"
        }
    }
}
