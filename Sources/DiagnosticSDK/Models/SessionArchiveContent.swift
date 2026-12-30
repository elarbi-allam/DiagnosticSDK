import Foundation

enum SessionArchiveDocument: Equatable {
    case sessionFile
    case htmlReport
    case textReport
    case encryptedSession(password: String)
}

enum SessionArchiveStep: Equatable {
    case preparingSession
    case writingDocument(SessionArchiveDocument)
    case addingScreenshot(number: Int, count: Int)
    case savingToHistory
}

struct SessionArchiveContent: Equatable {
    let documents: [SessionArchiveDocument]
    let screenshots: [CapturedScreenshot]

    var steps: [SessionArchiveStep] {
        let screenshotSteps = screenshots.indices.map {
            SessionArchiveStep.addingScreenshot(number: $0 + 1, count: screenshots.count)
        }
        guard !documents.isEmpty else { return screenshotSteps }
        return [.preparingSession] + documents.map(SessionArchiveStep.writingDocument) + screenshotSteps + [.savingToHistory]
    }
}

extension Progress {
    func completeStep() throws {
        completedUnitCount += 1
        try throwIfCancelled()
    }

    func throwIfCancelled() throws {
        guard !isCancelled else { throw CancellationError() }
    }
}
