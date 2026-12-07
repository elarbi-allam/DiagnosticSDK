import UIKit

final class DiagnosticReplayPulseView: UIView {

    private enum Appearance {
        static let ringColor = UIColor.systemRed
        static let ringWidth: CGFloat = 3
        static let restingOpacity: Float = 0.6
    }

    private enum Pulse {
        static let animationKey = "com.diagnosticsdk.replayPulse"
        static let duration: CFTimeInterval = 1.4
        static let finalScale: CGFloat = 1.55
        static let frameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
    }

    private let ringLayer = CAShapeLayer()

    var isActive = false {
        didSet {
            guard isActive != oldValue else { return }
            refreshPresentation()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        ringLayer.fillColor = UIColor.clear.cgColor
        ringLayer.strokeColor = Appearance.ringColor.cgColor
        ringLayer.lineWidth = Appearance.ringWidth
        ringLayer.opacity = Appearance.restingOpacity
        layer.addSublayer(ringLayer)
        observePulsingConditions()
        refreshPresentation()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        ringLayer.frame = bounds
        ringLayer.path = UIBezierPath(ovalIn: bounds).cgPath
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        refreshPulsing()
    }

    private func observePulsingConditions() {
        let notificationCenter = NotificationCenter.default
        notificationCenter.addObserver(
            self,
            selector: #selector(refreshPulsing),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
        notificationCenter.addObserver(
            self,
            selector: #selector(refreshPulsing),
            name: UIAccessibility.reduceMotionStatusDidChangeNotification,
            object: nil
        )
    }

    private func refreshPresentation() {
        isHidden = !isActive
        refreshPulsing()
    }

    @objc private func refreshPulsing() {
        let shouldPulse = isActive && window != nil && !UIAccessibility.isReduceMotionEnabled
        let isPulsing = ringLayer.animation(forKey: Pulse.animationKey) != nil

        if shouldPulse && !isPulsing {
            ringLayer.add(Self.makePulseAnimation(), forKey: Pulse.animationKey)
        } else if !shouldPulse && isPulsing {
            ringLayer.removeAnimation(forKey: Pulse.animationKey)
        }
    }

    private static func makePulseAnimation() -> CAAnimationGroup {
        let scaleAnimation = CABasicAnimation(keyPath: "transform.scale")
        scaleAnimation.fromValue = 1
        scaleAnimation.toValue = Pulse.finalScale

        let fadeAnimation = CABasicAnimation(keyPath: #keyPath(CALayer.opacity))
        fadeAnimation.fromValue = 1
        fadeAnimation.toValue = 0

        let pulseAnimation = CAAnimationGroup()
        pulseAnimation.animations = [scaleAnimation, fadeAnimation]
        pulseAnimation.duration = Pulse.duration
        pulseAnimation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        pulseAnimation.repeatCount = .infinity
        pulseAnimation.isRemovedOnCompletion = false
        pulseAnimation.preferredFrameRateRange = Pulse.frameRateRange
        return pulseAnimation
    }
}
