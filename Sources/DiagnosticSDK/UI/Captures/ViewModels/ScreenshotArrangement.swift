enum ScreenshotArrangement: String, CaseIterable, Identifiable {
    case byScreen
    case byTime

    var id: Self { self }

    var title: String {
        switch self {
        case .byScreen: return "By Screen"
        case .byTime: return "By Time"
        }
    }
}
