import SwiftUI
import UIKit

enum InteractionDiffSide: CaseIterable {
    case top
    case bottom

    var title: String {
        switch self {
        case .top: return "Request A"
        case .bottom: return "Request B"
        }
    }

    var badgeLetter: String {
        switch self {
        case .top: return "A"
        case .bottom: return "B"
        }
    }

    var changeMarker: String {
        switch self {
        case .top: return "+"
        case .bottom: return "−"
        }
    }

    var changeColor: UIColor {
        switch self {
        case .top: return .systemGreen
        case .bottom: return .systemRed
        }
    }

    var iconHelp: ReplayIconHelp {
        switch self {
        case .top:
            return ReplayIconHelp(
                symbolName: "a.circle.fill",
                tint: Color(changeColor),
                title: title,
                explanation: "Top pane. Green lines exist only in request A; dark green marks the exact characters that changed."
            )
        case .bottom:
            return ReplayIconHelp(
                symbolName: "b.circle.fill",
                tint: Color(changeColor),
                title: title,
                explanation: "Bottom pane. Red lines exist only in request B; dark red marks the exact characters that changed."
            )
        }
    }
}

extension InteractionDiffPart {
    var title: String {
        switch self {
        case .request: return "Request"
        case .response: return "Response"
        }
    }
}

extension InteractionDiffSection {
    var title: String {
        switch self {
        case .url: return "URL"
        case .query: return "Query"
        case .requestHeaders, .responseHeaders: return "Headers"
        case .requestBody, .responseBody: return "Body"
        case .status: return "Status"
        }
    }

    var emptyTitle: String {
        switch self {
        case .url: return "No URL"
        case .query: return "No query parameters"
        case .requestHeaders, .responseHeaders: return "No headers"
        case .requestBody, .responseBody: return "No body"
        case .status: return "No status"
        }
    }
}

extension InteractionSectionDiff {
    var accessibilityLabel: String {
        let sectionName = "\(section.part.title) \(section.title)"
        switch differenceCount {
        case 0: return "\(sectionName), identical"
        case 1: return "\(sectionName), 1 difference"
        default: return "\(sectionName), \(differenceCount) differences"
        }
    }
}
