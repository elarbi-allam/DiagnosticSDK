import Foundation

struct ReplayTimelineCursor {

    private var lastServedStateChangePosition: Int?
    private var servedPositions: Set<Int> = []

    func nextPosition(amongCandidatePositions candidatePositions: [Int], stateChangePositions: [Int]) -> Int? {
        let stageStart = lastServedStateChangePosition ?? Int.min
        let stageEnd = stateChangePositions.first { $0 > stageStart } ?? Int.max
        let currentStagePositions = candidatePositions.filter { $0 > stageStart && $0 <= stageEnd }

        if let nextUnservedPosition = currentStagePositions.first(where: { !servedPositions.contains($0) }) {
            return nextUnservedPosition
        }
        if let lastStagePosition = currentStagePositions.last {
            return lastStagePosition
        }
        if let latestEarlierPosition = candidatePositions.last(where: { $0 <= stageStart }) {
            return latestEarlierPosition
        }
        return candidatePositions.first
    }

    mutating func markServed(position: Int, changesServerState: Bool) {
        servedPositions.insert(position)
        if changesServerState {
            lastServedStateChangePosition = max(lastServedStateChangePosition ?? position, position)
        }
    }
}
