import Foundation
import Combine

struct ReplayMismatch: Equatable {
    let route: ReplayRoute
    let closestInteractionID: String
    let differences: Set<ReplayRequestDifference>
}

struct ReplayMismatchRecord: Equatable {
    let mismatch: ReplayMismatch
    var occurrenceCount: Int
    var lastOccurredAt: Date
}

struct ReplayActivity: Equatable {
    var servedCountsByInteractionID: [String: Int] = [:]
    var mismatchRecords: [ReplayMismatchRecord] = []
}

final class ReplayActivityJournal {

    static let shared = ReplayActivityJournal()

    private static let maximumMismatchRecordCount = 50

    private let lock = NSLock()
    private let activitySubject = CurrentValueSubject<ReplayActivity, Never>(ReplayActivity())
    private var traceActivationID: UUID?

    var activityPublisher: AnyPublisher<ReplayActivity, Never> {
        activitySubject.eraseToAnyPublisher()
    }

    func recordServedInteraction(withID interactionID: String, traceActivationID: UUID) {
        updateActivity(of: traceActivationID) { activity in
            activity.servedCountsByInteractionID[interactionID, default: 0] += 1
        }
    }

    func recordMismatch(_ mismatch: ReplayMismatch, at date: Date = Date(), traceActivationID: UUID) {
        updateActivity(of: traceActivationID) { activity in
            if let recordIndex = activity.mismatchRecords.firstIndex(where: { $0.mismatch == mismatch }) {
                activity.mismatchRecords[recordIndex].occurrenceCount += 1
                activity.mismatchRecords[recordIndex].lastOccurredAt = date
                return
            }
            activity.mismatchRecords.append(
                ReplayMismatchRecord(mismatch: mismatch, occurrenceCount: 1, lastOccurredAt: date)
            )
            if activity.mismatchRecords.count > Self.maximumMismatchRecordCount {
                activity.mismatchRecords.removeFirst()
            }
        }
    }

    func resetActivity(for traceActivationID: UUID) {
        updateActivity(of: traceActivationID) { _ in }
    }

    private func updateActivity(of traceActivationID: UUID, _ update: (inout ReplayActivity) -> Void) {
        lock.lock()
        defer { lock.unlock() }

        var activity = self.traceActivationID == traceActivationID ? activitySubject.value : ReplayActivity()
        self.traceActivationID = traceActivationID
        update(&activity)
        activitySubject.send(activity)
    }
}
