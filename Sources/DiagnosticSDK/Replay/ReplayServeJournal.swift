import Foundation
import Combine

final class ReplayServeJournal {
    static let shared = ReplayServeJournal()

    private let lock = NSLock()
    private var storedServedCounts: [String: Int] = [:]
    private let servedCountsSubject = CurrentValueSubject<[String: Int], Never>([:])

    var servedCountsByInteractionID: [String: Int] {
        lock.lock()
        defer { lock.unlock() }
        return storedServedCounts
    }

    var servedCountsPublisher: AnyPublisher<[String: Int], Never> {
        servedCountsSubject
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    func recordServing(ofInteractionID interactionID: String) {
        lock.lock()
        defer { lock.unlock() }
        storedServedCounts[interactionID, default: 0] += 1
        servedCountsSubject.send(storedServedCounts)
    }

    func recordServing(ofInteractionSelectedBy selectInteraction: ([String: Int]) -> NetworkInteraction?) -> NetworkInteraction? {
        lock.lock()
        defer { lock.unlock() }
        guard let selectedInteraction = selectInteraction(storedServedCounts) else { return nil }
        storedServedCounts[selectedInteraction.id, default: 0] += 1
        servedCountsSubject.send(storedServedCounts)
        return selectedInteraction
    }

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        storedServedCounts = [:]
        servedCountsSubject.send(storedServedCounts)
    }
}

struct ReplaySessionProgress: Equatable {
    static let empty = ReplaySessionProgress(servedRecordingCount: 0, replayableRecordingCount: 0)

    let servedRecordingCount: Int
    let replayableRecordingCount: Int

    init(servedRecordingCount: Int, replayableRecordingCount: Int) {
        self.servedRecordingCount = servedRecordingCount
        self.replayableRecordingCount = replayableRecordingCount
    }

    init(replayableRecordingIDs: [String], servedCountsByInteractionID: [String: Int]) {
        self.init(
            servedRecordingCount: Set(replayableRecordingIDs).filter { servedCountsByInteractionID[$0] != nil }.count,
            replayableRecordingCount: replayableRecordingIDs.count
        )
    }

    var fractionServed: Double {
        replayableRecordingCount == 0 ? 0 : Double(servedRecordingCount) / Double(replayableRecordingCount)
    }
}
