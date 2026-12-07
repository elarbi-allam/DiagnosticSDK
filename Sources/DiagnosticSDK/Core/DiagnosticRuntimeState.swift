import Foundation

enum DiagnosticRuntimeState {
    static let isRunning = LockedValue(false)
    static let isDashboardVisible = LockedValue(false)
}
