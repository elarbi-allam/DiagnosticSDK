import Foundation

protocol SessionReportRendering {
    var fileExtension: String { get }
    func renderDocumentStart(_ summary: SessionReportSummary) -> String
    func renderScreenStart(_ screen: SessionReportScreenHeader) -> String
    func renderEntry(_ entry: SessionReportEntry) -> String
    func renderScreenEnd() -> String
    func renderDocumentEnd() -> String
}

struct PlainTextSessionReportRenderer: SessionReportRendering {

    let fileExtension = "txt"
    var sdkVersion = DiagnosticSDKVersion.current

    func renderDocumentStart(_ summary: SessionReportSummary) -> String {
        var lines = PlainTextReportLayout.logoLines(sdkVersion: sdkVersion)
        lines += [""] + detailsLines(of: summary.details)
        lines += [""] + PlainTextReportLayout.box(title: "SUMMARY", rows: summaryRows(of: summary))
        lines += [""] + PlainTextReportLayout.box(title: "HOSTS", rows: PlainTextReportLayout.table(
            columns: [.init(title: "Host"), .init(title: "Requests", isRightAligned: true), .init(title: "Failed", isRightAligned: true)],
            rows: summary.hosts.map { [$0.name, "\($0.requestCount)", "\($0.failedRequestCount)"] }
        ))
        if !summary.screens.isEmpty {
            lines += [""] + PlainTextReportLayout.box(title: "SCREENS", rows: PlainTextReportLayout.table(
                columns: [.init(title: "#", isRightAligned: true), .init(title: "Screen"), .init(title: "Time"), .init(title: "Requests", isRightAligned: true)],
                rows: summary.screens.map { ["\($0.number)", $0.shortName, $0.enteredAtText, "\($0.requestCount)"] }
            ))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    func renderScreenStart(_ screen: SessionReportScreenHeader) -> String {
        "\n" + PlainTextReportLayout.banner("Screen \(screen.number) - \(screen.shortName) - \(screen.enteredAtText)") + "\n"
    }

    func renderEntry(_ entry: SessionReportEntry) -> String {
        var lines = [PlainTextReportLayout.rule(title: "#\(entry.number) ─ \(entry.status.label)", kind: .top)]
        var overview = PlainTextReportLayout.wrapped("[\(entry.status.text)] \(entry.method) \(entry.urlParts?.path ?? entry.pathAndQuery)", continuationIndentation: "  ")
        overview += PlainTextReportLayout.alignedPairs(
            [("Base URL", entry.urlParts?.baseURL ?? entry.host), ("Started", entry.startedAtText), ("Duration", entry.durationText)],
            separator: "  "
        )
        lines += overview.map(PlainTextReportLayout.framed)
        if let queryParameters = entry.urlParts?.queryParameters, !queryParameters.isEmpty {
            lines += section(
                title: "Query parameters (\(queryParameters.count))",
                contentLines: PlainTextReportLayout.alignedPairs(queryParameters.map { ($0.name, $0.value) }, separator: " = ")
            )
        }
        lines += messageSections(title: "Request", message: entry.request)
        if let response = entry.response {
            lines += messageSections(title: "Response", message: response)
        } else {
            lines += section(title: "Response", contentLines: ["No response received."])
        }
        if let errorDescription = entry.errorDescription {
            lines += section(title: "Error", contentLines: PlainTextReportLayout.wrapped(errorDescription, continuationIndentation: ""))
        }
        if !entry.timingRows.isEmpty {
            lines += section(
                title: "Timing",
                contentLines: PlainTextReportLayout.alignedPairs(entry.timingRows.map { ($0.title, $0.value) }, separator: "  ")
            )
        }
        lines.append(PlainTextReportLayout.rule(title: nil, kind: .bottom))
        return "\n" + lines.joined(separator: "\n") + "\n"
    }

    func renderScreenEnd() -> String {
        ""
    }

    func renderDocumentEnd() -> String {
        "\n" + PlainTextReportLayout.banner("END OF REPORT") + "\n"
    }

    private func detailsLines(of details: SessionDetailsContent) -> [String] {
        let keyWidth = details.groups.flatMap(\.rows).map(\.title.count).max() ?? 0
        let groupLines = details.groups.enumerated().flatMap { index, group in
            [PlainTextReportLayout.rule(title: group.role.rawValue.uppercased(), kind: index == 0 ? .top : .divider)]
                + PlainTextReportLayout.alignedPairs(group.rows.map { ($0.title, $0.value) }, separator: " : ", minimumKeyWidth: keyWidth)
                    .map(PlainTextReportLayout.framed)
        }
        return groupLines + [PlainTextReportLayout.rule(title: nil, kind: .bottom)]
    }

    private func summaryRows(of summary: SessionReportSummary) -> [String] {
        let statusText = summary.statusFamilyCounts.isEmpty
            ? "None"
            : summary.statusFamilyCounts.map { "\($0.family.rawValue) \($0.count)" }.joined(separator: "   ")
        var pairs = [
            ("Requests", "\(summary.requestCount) on \(SessionReportCountFormatting.text(count: summary.screens.count, noun: "screen"))"),
            ("Status", statusText)
        ]
        if !summary.slowestRequests.isEmpty {
            pairs.append(("Slowest", summary.slowestRequests.map { "#\($0.number) \(readableDuration(milliseconds: $0.durationMs))" }.joined(separator: "   ")))
        }
        var rows = PlainTextReportLayout.alignedPairs(pairs, separator: "  ")
        if !summary.failedRequests.isEmpty {
            rows += ["", "Problems"]
            rows += PlainTextReportLayout.table(
                columns: [.init(title: "#", isRightAligned: true), .init(title: "Reason"), .init(title: "Endpoint")],
                rows: summary.failedRequests.map { ["#\($0.number)", $0.reason, $0.path] }
            ).map { "  " + $0 }
        }
        return rows
    }

    private func messageSections(title: String, message: SessionReportMessage) -> [String] {
        let headerLines = message.headers.isEmpty
            ? ["None"]
            : message.headers.flatMap { PlainTextReportLayout.wrapped("\($0.name): \($0.value)", continuationIndentation: "  ") }
        return section(title: "\(title) headers (\(message.headers.count))", contentLines: headerLines)
            + section(title: "\(title) body - \(message.bodyTitleParts.joined(separator: " - "))", contentLines: bodyLines(of: message))
    }

    private func bodyLines(of message: SessionReportMessage) -> [String] {
        switch message.body {
        case .text(let text) where message.bodySyntax == .formFields:
            let fields = text.components(separatedBy: .newlines).map { line -> (String, String) in
                let keyAndValue = line.components(separatedBy: " = ")
                return (keyAndValue[0], keyAndValue.dropFirst().joined(separator: " = "))
            }
            return PlainTextReportLayout.alignedPairs(fields, separator: " = ")
        case .json(let text), .text(let text):
            return text.components(separatedBy: .newlines).flatMap { line in
                PlainTextReportLayout.wrapped(line, continuationIndentation: String(line.prefix { $0 == " " }))
            }
        case .placeholder(let message):
            return PlainTextReportLayout.wrapped(message, continuationIndentation: "")
        }
    }

    private func section(title: String, contentLines: [String]) -> [String] {
        [PlainTextReportLayout.framed(""), PlainTextReportLayout.rule(title: title, kind: .divider)]
            + contentLines.map { PlainTextReportLayout.framed(PlainTextReportLayout.sectionIndentation + $0) }
    }

    private func readableDuration(milliseconds: Int) -> String {
        milliseconds < 1000 ? "\(milliseconds) ms" : String(format: "%.1f s", Double(milliseconds) / 1000)
    }
}

enum PlainTextReportLayout {

    struct Column {
        let title: String
        var isRightAligned = false
    }

    enum RuleKind {
        case top
        case divider
        case bottom
    }

    static let lineWidth = 74
    static let contentWidth = lineWidth - 4
    static let sectionIndentation = "  "

    private static let continuationMarker = "↳ "
    private static let columnSeparator = "  "
    private static let minimumTextColumnWidth = 12
    private static let preferredBreakCharacters: Set<Character> = [" ", "/", ",", "&", ";"]

    static func logoLines(sdkVersion: String) -> [String] {
        let title = "  Network session report"
        let versionText = sdkVersion.isEmpty ? "" : "v\(sdkVersion)    "
        let titleLine = "|" + padded(title, toWidth: lineWidth - 2 - versionText.count) + versionText + "|"
        return logoArtLines + [titleLine] + logoClosingLines
    }

    private static let logoClosingLines = [
        "|                                                                        |",
        "+------------------------------------------------------------------------+"
    ]

    private static let logoArtLines = [
        "+------------------------------------------------------------------------+",
        "|                                                                        |",
        "|   ____   ___     _      ____  _   _   ___   ____   _____  ___   ____   |",
        "|  |  _ \\ |_ _|   / \\    / ___|| \\ | | / _ \\ / ___| |_   _||_ _| / ___|  |",
        "|  | | | | | |   / _ \\  | |  _ |  \\| || | | |\\___ \\   | |   | | | |      |",
        "|  | |_| | | |  / ___ \\ | |_| || |\\  || |_| | ___) |  | |   | | | |___   |",
        "|  |____/ |___|/_/   \\_\\ \\____||_| \\_| \\___/ |____/   |_|  |___| \\____|  |",
        "|                                                                        |",
        "|                           ____   ____   _  __                          |",
        "|                          / ___| |  _ \\ | |/ /                          |",
        "|                          \\___ \\ | | | || ' /                           |",
        "|                           ___) || |_| || . \\                           |",
        "|                          |____/ |____/ |_|\\_\\                          |",
        "|                                                                        |"
    ]

    static func framed(_ text: String) -> String {
        "│ " + padded(text, toWidth: contentWidth) + " │"
    }

    static func rule(title: String?, kind: RuleKind) -> String {
        let (leftCorner, rightCorner): (String, String) = {
            switch kind {
            case .top: return ("┌", "┐")
            case .divider: return ("├", "┤")
            case .bottom: return ("└", "┘")
            }
        }()
        let head = title.map { "\(leftCorner)─ \($0) " } ?? leftCorner
        return head + String(repeating: "─", count: max(lineWidth - head.count - 1, 0)) + rightCorner
    }

    static func banner(_ title: String) -> String {
        let head = "══ \(title) "
        return head + String(repeating: "═", count: max(lineWidth - head.count, 0))
    }

    static func box(title: String, rows: [String]) -> [String] {
        [rule(title: title, kind: .top)] + rows.map(framed) + [rule(title: nil, kind: .bottom)]
    }

    static func alignedPairs(_ pairs: [(String, String)], separator: String, minimumKeyWidth: Int = 0) -> [String] {
        let keyWidth = max(pairs.map(\.0.count).max() ?? 0, minimumKeyWidth)
        return pairs.flatMap { key, value in
            let prefix = padded(key, toWidth: keyWidth) + separator
            return wrapped(prefix + value, continuationIndentation: String(repeating: " ", count: min(prefix.count, contentWidth / 2)))
        }
    }

    static func table(columns: [Column], rows: [[String]]) -> [String] {
        let tableWidth = contentWidth - sectionIndentation.count
        let columnWidths = fittedColumnWidths(of: columns, rows: rows, tableWidth: tableWidth)
        func line(_ cells: [String]) -> String {
            cells.indices.map { index in
                let width = columnWidths[index]
                let cell = truncatedFromStart(cells[index], width: width)
                return columns[index].isRightAligned
                    ? String(repeating: " ", count: max(width - cell.count, 0)) + cell
                    : padded(cell, toWidth: width)
            }
            .joined(separator: columnSeparator)
            .replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
        }
        let separator = columnWidths.map { String(repeating: "-", count: $0) }.joined(separator: columnSeparator)
        return [line(columns.map(\.title)), String(separator.prefix(tableWidth))] + rows.map(line)
    }

    private static func fittedColumnWidths(of columns: [Column], rows: [[String]], tableWidth: Int) -> [Int] {
        var columnWidths = columns.indices.map { index in
            ([columns[index].title] + rows.map { $0[index] }).map(\.count).max() ?? 0
        }
        var excessWidth = columnWidths.reduce((columns.count - 1) * columnSeparator.count, +) - tableWidth
        for index in columns.indices.reversed() where excessWidth > 0 && !columns[index].isRightAligned {
            let reduction = min(excessWidth, max(columnWidths[index] - minimumTextColumnWidth, 0))
            columnWidths[index] -= reduction
            excessWidth -= reduction
        }
        return columnWidths
    }

    static func wrapped(_ text: String, continuationIndentation: String) -> [String] {
        let characters = Array(text.replacingOccurrences(of: "\t", with: "    "))
        let availableWidth = contentWidth - sectionIndentation.count
        guard characters.count > availableWidth else { return [String(characters)] }
        let continuationPrefix = continuationIndentation + continuationMarker
        let continuationWidth = max(availableWidth - continuationPrefix.count, availableWidth / 2)
        var lines: [String] = []
        var start = 0
        while start < characters.count {
            let width = lines.isEmpty ? availableWidth : continuationWidth
            var end = min(start + width, characters.count)
            if end < characters.count,
               let breakIndex = (start + width / 2..<end).last(where: { preferredBreakCharacters.contains(characters[$0]) }) {
                end = breakIndex + 1
            }
            let piece = String(characters[start..<end]).trimmingCharacters(in: lines.isEmpty ? [] : .whitespaces)
            lines.append(lines.isEmpty ? piece.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) : continuationPrefix + piece)
            start = end
            while start < characters.count, characters[start] == " " {
                start += 1
            }
        }
        return lines
    }

    private static func padded(_ text: String, toWidth width: Int) -> String {
        text + String(repeating: " ", count: max(width - text.count, 0))
    }

    private static func truncatedFromStart(_ text: String, width: Int) -> String {
        guard text.count > width, width > 3 else { return text }
        return "..." + text.suffix(width - 3)
    }
}
