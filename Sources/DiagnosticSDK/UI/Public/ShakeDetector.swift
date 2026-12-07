import UIKit

#if canImport(DiagnosticSDKObjC)
import DiagnosticSDKObjC
#endif

enum ShakeDetector {
    private typealias MotionEndedImplementation = @convention(c) (AnyObject, Selector, UIEvent.EventSubtype, UIEvent?) -> Void
    private typealias MotionEndedBlock = @convention(block) (UIWindow, UIEvent.EventSubtype, UIEvent?) -> Void

    private static let installation: Void = {
        let motionEndedSelector = #selector(UIResponder.motionEnded(_:with:))
        DiagnosticSDKMethodSwizzling.replaceInstanceMethod(motionEndedSelector, of: UIWindow.self) { originalImplementation in
            let originalMotionEnded = unsafeBitCast(originalImplementation, to: MotionEndedImplementation.self)
            let chainedMotionEnded: MotionEndedBlock = { window, motion, event in
                originalMotionEnded(window, motionEndedSelector, motion, event)
                guard motion == .motionShake else { return }
                handleShake()
            }
            return chainedMotionEnded as AnyObject
        }
    }()

    static func install() {
        installation
    }

    private static func handleShake() {
        guard DiagnosticRuntimeState.isRunning.value,
              DiagnosticConfiguration.current.triggers.contains(.shake) else { return }
        MainActor.assumeIsolated {
            DiagnosticUIManager.shared.presentDashboard()
        }
    }
}
