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
        var lineIdentifiers: [String: Int] = [:]
        let identifier: (String) -> Int = { line in
            if let knownIdentifier = lineIdentifiers[line] { return knownIdentifier }
            let newIdentifier = lineIdentifiers.count
            lineIdentifiers[line] = newIdentifier
            return newIdentifier
        }
        let oldIdentifiers = oldLines.map(identifier)
        let newIdentifiers = newLines.map(identifier)
        return anchoredEdits(old: oldIdentifiers[...], new: newIdentifiers[...])
    }

    private static func anchoredEdits(old oldLines: ArraySlice<Int>, new newLines: ArraySlice<Int>) -> [Edit] {
        var oldLower = oldLines.startIndex
        var newLower = newLines.startIndex
        var prefixEdits: [Edit] = []
        while oldLower < oldLines.endIndex, newLower < newLines.endIndex, oldLines[oldLower] == newLines[newLower] {
            prefixEdits.append(.keep(oldIndex: oldLower, newIndex: newLower))
            oldLower += 1
            newLower += 1
        }
        var oldUpper = oldLines.endIndex
        var newUpper = newLines.endIndex
        var suffixEdits: [Edit] = []
        while oldUpper > oldLower, newUpper > newLower, oldLines[oldUpper - 1] == newLines[newUpper - 1] {
            oldUpper -= 1
            newUpper -= 1
            suffixEdits.append(.keep(oldIndex: oldUpper, newIndex: newUpper))
        }

        let oldMiddle = oldLines[oldLower..<oldUpper]
        let newMiddle = newLines[newLower..<newUpper]
        let anchors = uniqueLineAnchors(old: oldMiddle, new: newMiddle)
        var middleEdits: [Edit] = []
        if anchors.isEmpty {
            middleEdits = shortestEditScript(old: oldMiddle, new: newMiddle)
        } else {
            var oldGapStart = oldLower
            var newGapStart = newLower
            for anchor in anchors {
                middleEdits += anchoredEdits(old: oldLines[oldGapStart..<anchor.oldIndex], new: newLines[newGapStart..<anchor.newIndex])
                middleEdits.append(.keep(oldIndex: anchor.oldIndex, newIndex: anchor.newIndex))
                oldGapStart = anchor.oldIndex + 1
                newGapStart = anchor.newIndex + 1
            }
            middleEdits += anchoredEdits(old: oldLines[oldGapStart..<oldUpper], new: newLines[newGapStart..<newUpper])
        }
        return prefixEdits + middleEdits + suffixEdits.reversed()
    }

    private static func uniqueLineAnchors(old oldLines: ArraySlice<Int>, new newLines: ArraySlice<Int>) -> [(oldIndex: Int, newIndex: Int)] {
        var occurrences: [Int: (oldCount: Int, oldIndex: Int, newCount: Int, newIndex: Int)] = [:]
        for oldIndex in oldLines.indices {
            let current = occurrences[oldLines[oldIndex]] ?? (0, oldIndex, 0, 0)
            occurrences[oldLines[oldIndex]] = (current.oldCount + 1, current.oldIndex, current.newCount, current.newIndex)
        }
        for newIndex in newLines.indices {
            guard let current = occurrences[newLines[newIndex]] else { continue }
            occurrences[newLines[newIndex]] = (current.oldCount, current.oldIndex, current.newCount + 1, newIndex)
        }
        let uniquePairs = occurrences.values
            .filter { $0.oldCount == 1 && $0.newCount == 1 }
            .map { (oldIndex: $0.oldIndex, newIndex: $0.newIndex) }
            .sorted { $0.oldIndex < $1.oldIndex }
        return longestIncreasingSubsequence(of: uniquePairs)
    }

    private static func longestIncreasingSubsequence(of pairs: [(oldIndex: Int, newIndex: Int)]) -> [(oldIndex: Int, newIndex: Int)] {
        var tailPairIndices: [Int] = []
        var previousPairIndices = [Int](repeating: -1, count: pairs.count)
        for pairIndex in pairs.indices {
            var lowerBound = 0
            var upperBound = tailPairIndices.count
            while lowerBound < upperBound {
                let middle = (lowerBound + upperBound) / 2
                if pairs[tailPairIndices[middle]].newIndex < pairs[pairIndex].newIndex {
                    lowerBound = middle + 1
                } else {
                    upperBound = middle
                }
            }
            if lowerBound > 0 {
                previousPairIndices[pairIndex] = tailPairIndices[lowerBound - 1]
            }
            if lowerBound == tailPairIndices.count {
                tailPairIndices.append(pairIndex)
            } else {
                tailPairIndices[lowerBound] = pairIndex
            }
        }
        var subsequence: [(oldIndex: Int, newIndex: Int)] = []
        var pairIndex = tailPairIndices.last ?? -1
        while pairIndex >= 0 {
            subsequence.append(pairs[pairIndex])
            pairIndex = previousPairIndices[pairIndex]
        }
        return subsequence.reversed()
    }

    private static func shortestEditScript(old oldLines: ArraySlice<Int>, new newLines: ArraySlice<Int>) -> [Edit] {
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
