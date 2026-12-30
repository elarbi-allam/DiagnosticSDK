struct ScreenshotSlideSelection {
    private let orderedIDs: [CapturedScreenshot.ID]
    private let initialSelection: Set<CapturedScreenshot.ID>
    private let anchorIndex: Int
    private let isAdding: Bool

    init?(
        startingAt anchorID: CapturedScreenshot.ID,
        orderedIDs: [CapturedScreenshot.ID],
        initialSelection: Set<CapturedScreenshot.ID>
    ) {
        guard let anchorIndex = orderedIDs.firstIndex(of: anchorID) else { return nil }
        self.orderedIDs = orderedIDs
        self.initialSelection = initialSelection
        self.anchorIndex = anchorIndex
        self.isAdding = !initialSelection.contains(anchorID)
    }

    func selection(reaching currentID: CapturedScreenshot.ID) -> Set<CapturedScreenshot.ID>? {
        guard let currentIndex = orderedIDs.firstIndex(of: currentID) else { return nil }
        let crossedIDs = orderedIDs[min(anchorIndex, currentIndex)...max(anchorIndex, currentIndex)]
        return isAdding ? initialSelection.union(crossedIDs) : initialSelection.subtracting(crossedIDs)
    }
}
