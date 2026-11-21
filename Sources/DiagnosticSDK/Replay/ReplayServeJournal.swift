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
        storedServedCounts[interactionID, default: 0] += 1
        let servedCounts = storedServedCounts
        lock.unlock()
        servedCountsSubject.send(servedCounts)
    }

    func reset() {
        lock.lock()
        storedServedCounts = [:]
        lock.unlock()
        servedCountsSubject.send([:])
    }
}
