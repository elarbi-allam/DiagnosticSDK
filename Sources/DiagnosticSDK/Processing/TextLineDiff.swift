import Foundation

struct TextDiffLine: Equatable {
    let lineNumber: Int
    let text: String
    let isChanged: Bool
    let changedCharacterRange: NSRange?
}

struct TextDiffRow: Equatable {
    let oldLine: TextDiffLine?
    let newLine: TextDiffLine?

    var isDifference: Bool {
        oldLine?.isChanged != false || newLine?.isChanged != false
    }
}

enum TextLineDiff {

    private enum Edit {
        case keep(oldIndex: Int, newIndex: Int)
        case remove(oldIndex: Int)
        case insert(newIndex: Int)
    }

    private static let maximumSearchedEditDistance = 1_000

    static func alignedRows(old oldLines: [String], new newLines: [String]) -> [TextDiffRow] {
        var rows: [TextDiffRow] = []
        var pendingRemovedIndices: [Int] = []
        var pendingInsertedIndices: [Int] = []

        func flushPendingChanges() {
            for pairIndex in 0..<max(pendingRemovedIndices.count, pendingInsertedIndices.count) {
                let oldIndex = pairIndex < pendingRemovedIndices.count ? pendingRemovedIndices[pairIndex] : nil
                let newIndex = pairIndex < pendingInsertedIndices.count ? pendingInsertedIndices[pairIndex] : nil
                let changedRanges = oldIndex.flatMap { oldIndex in
                    newIndex.map { changedCharacterRanges(old: oldLines[oldIndex], new: newLines[$0]) }
                }
                rows.append(TextDiffRow(
                    oldLine: oldIndex.map { changedLine(at: $0, of: oldLines, highlighting: changedRanges?.old) },
                    newLine: newIndex.map { changedLine(at: $0, of: newLines, highlighting: changedRanges?.new) }
                ))
            }
            pendingRemovedIndices.removeAll()
            pendingInsertedIndices.removeAll()
        }

        for edit in edits(old: oldLines, new: newLines) {
            switch edit {
            case .keep(let oldIndex, let newIndex):
                flushPendingChanges()
                rows.append(TextDiffRow(
                    oldLine: TextDiffLine(lineNumber: oldIndex + 1, text: oldLines[oldIndex], isChanged: false, changedCharacterRange: nil),
                    newLine: TextDiffLine(lineNumber: newIndex + 1, text: newLines[newIndex], isChanged: false, changedCharacterRange: nil)
                ))
            case .remove(let oldIndex):
                pendingRemovedIndices.append(oldIndex)
            case .insert(let newIndex):
                pendingInsertedIndices.append(newIndex)
            }
        }
        flushPendingChanges()
        return rows
    }

    static func changedCharacterRanges(old oldText: String, new newText: String) -> (old: NSRange, new: NSRange) {
        let oldCharacters = Array(oldText)
        let newCharacters = Array(newText)
        let sharedLength = min(oldCharacters.count, newCharacters.count)
        var commonPrefixLength = 0
        while commonPrefixLength < sharedLength, oldCharacters[commonPrefixLength] == newCharacters[commonPrefixLength] {
            commonPrefixLength += 1
        }
        var commonSuffixLength = 0
        while commonSuffixLength < sharedLength - commonPrefixLength,
              oldCharacters[oldCharacters.count - 1 - commonSuffixLength] == newCharacters[newCharacters.count - 1 - commonSuffixLength] {
            commonSuffixLength += 1
        }
        return (
            utf16Range(in: oldText, droppingFirst: commonPrefixLength, last: commonSuffixLength),
            utf16Range(in: newText, droppingFirst: commonPrefixLength, last: commonSuffixLength)
        )
    }

    private static func utf16Range(in text: String, droppingFirst prefixLength: Int, last suffixLength: Int) -> NSRange {
        let lowerBound = text.index(text.startIndex, offsetBy: prefixLength)
        let upperBound = text.index(text.endIndex, offsetBy: -suffixLength)
        return NSRange(lowerBound..<upperBound, in: text)
    }

    private static func changedLine(at index: Int, of lines: [String], highlighting changedCharacterRange: NSRange?) -> TextDiffLine {
        TextDiffLine(
            lineNumber: index + 1,
            text: lines[index],
            isChanged: true,
            changedCharacterRange: changedCharacterRange.flatMap { $0.length > 0 ? $0 : nil }
        )
    }

    private static func edits(old oldLines: [String], new newLines: [String]) -> [Edit] {
        var commonPrefixCount = 0
        while commonPrefixCount < min(oldLines.count, newLines.count), oldLines[commonPrefixCount] == newLines[commonPrefixCount] {
            commonPrefixCount += 1
        }
        var commonSuffixCount = 0
        while commonSuffixCount < min(oldLines.count, newLines.count) - commonPrefixCount,
              oldLines[oldLines.count - 1 - commonSuffixCount] == newLines[newLines.count - 1 - commonSuffixCount] {
            commonSuffixCount += 1
        }

        let prefixEdits = (0..<commonPrefixCount).map { Edit.keep(oldIndex: $0, newIndex: $0) }
        let middleEdits = shortestEditScript(
            old: oldLines[commonPrefixCount..<(oldLines.count - commonSuffixCount)],
            new: newLines[commonPrefixCount..<(newLines.count - commonSuffixCount)]
        )
        let suffixEdits = (0..<commonSuffixCount).map { suffixOffset in
            Edit.keep(
                oldIndex: oldLines.count - commonSuffixCount + suffixOffset,
                newIndex: newLines.count - commonSuffixCount + suffixOffset
            )
        }
        return prefixEdits + middleEdits + suffixEdits
    }

    private static func shortestEditScript(old oldLines: ArraySlice<String>, new newLines: ArraySlice<String>) -> [Edit] {
        let oldCount = oldLines.count
        let newCount = newLines.count
        let oldStart = oldLines.startIndex
        let newStart = newLines.startIndex
        let wholesaleReplacement = oldLines.indices.map { Edit.remove(oldIndex: $0) } + newLines.indices.map { Edit.insert(newIndex: $0) }
        guard oldCount > 0, newCount > 0 else { return wholesaleReplacement }

        let searchedEditDistanceLimit = min(oldCount + newCount, maximumSearchedEditDistance)
        let diagonalOffset = searchedEditDistanceLimit + 1
        var furthestOldIndexByDiagonal = [Int](repeating: 0, count: 2 * diagonalOffset + 1)
        var furthestOldIndexSnapshots: [ArraySlice<Int>] = []
        var foundEditDistance: Int?

        searchLoop: for editDistance in 0...searchedEditDistanceLimit {
            furthestOldIndexSnapshots.append(furthestOldIndexByDiagonal[(diagonalOffset - editDistance)...(diagonalOffset + editDistance)])
            for diagonal in stride(from: -editDistance, through: editDistance, by: 2) {
                let goesDown = isDownMove(onDiagonal: diagonal, editDistance: editDistance) { furthestOldIndexByDiagonal[diagonalOffset + $0] }
                var oldIndex = goesDown
                    ? furthestOldIndexByDiagonal[diagonalOffset + diagonal + 1]
                    : furthestOldIndexByDiagonal[diagonalOffset + diagonal - 1] + 1
                var newIndex = oldIndex - diagonal
                while oldIndex < oldCount, newIndex < newCount, oldLines[oldStart + oldIndex] == newLines[newStart + newIndex] {
                    oldIndex += 1
                    newIndex += 1
                }
                furthestOldIndexByDiagonal[diagonalOffset + diagonal] = oldIndex
                if oldIndex >= oldCount, newIndex >= newCount {
                    foundEditDistance = editDistance
                    break searchLoop
                }
            }
        }
        guard let foundEditDistance else { return wholesaleReplacement }

        var edits: [Edit] = []
        var oldIndex = oldCount
        var newIndex = newCount
        for editDistance in stride(from: foundEditDistance, through: 0, by: -1) {
            let snapshot = furthestOldIndexSnapshots[editDistance]
            let furthestOldIndex: (Int) -> Int = { snapshot[diagonalOffset + $0] }
            let diagonal = oldIndex - newIndex
            let goesDown = isDownMove(onDiagonal: diagonal, editDistance: editDistance, furthestOldIndex: furthestOldIndex)
            let previousDiagonal = goesDown ? diagonal + 1 : diagonal - 1
            let previousOldIndex = editDistance == 0 ? 0 : furthestOldIndex(previousDiagonal)
            let previousNewIndex = editDistance == 0 ? 0 : previousOldIndex - previousDiagonal
            while oldIndex > previousOldIndex, newIndex > previousNewIndex {
                oldIndex -= 1
                newIndex -= 1
                edits.append(.keep(oldIndex: oldStart + oldIndex, newIndex: newStart + newIndex))
            }
            guard editDistance > 0 else { break }
            if goesDown {
                newIndex -= 1
                edits.append(.insert(newIndex: newStart + newIndex))
            } else {
                oldIndex -= 1
                edits.append(.remove(oldIndex: oldStart + oldIndex))
            }
        }
        return edits.reversed()
    }

    private static func isDownMove(onDiagonal diagonal: Int, editDistance: Int, furthestOldIndex: (Int) -> Int) -> Bool {
        diagonal == -editDistance || (diagonal != editDistance && furthestOldIndex(diagonal - 1) < furthestOldIndex(diagonal + 1))
    }
}
