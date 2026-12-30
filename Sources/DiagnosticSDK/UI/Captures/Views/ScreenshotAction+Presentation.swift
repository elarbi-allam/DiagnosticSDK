extension ScreenshotAction {
    var symbolName: String {
        switch self {
        case .open: return "arrow.up.left.and.arrow.down.right"
        case .editNote: return "text.bubble"
        case .annotate: return "pencil.tip.crop.circle"
        case .share: return "square.and.arrow.up"
        case .delete: return "trash"
        }
    }

    func title(hasNote: Bool) -> String {
        switch self {
        case .open: return "View Full Screen"
        case .editNote: return hasNote ? "Edit Note" : "Add Note"
        case .annotate: return "Annotate"
        case .share: return "Share"
        case .delete: return "Delete"
        }
    }
}
