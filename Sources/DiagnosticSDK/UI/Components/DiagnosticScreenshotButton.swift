import UIKit

final class DiagnosticScreenshotButton: UIButton {

    private enum Metrics {
        static let symbolPointSize: CGFloat = 16
        static let badgeHeight: CGFloat = 18
        static let badgeHorizontalPadding: CGFloat = 5
        static let badgeOverlap: CGFloat = 6
        static let maximumDisplayedCount = 99
        static let busyOpacityRatio: CGFloat = 0.5
    }

    var screenshotCount = 0 {
        didSet {
            guard screenshotCount != oldValue else { return }
            refreshBadge()
        }
    }

    var visiblePath: UIBezierPath {
        let visiblePath = UIBezierPath(ovalIn: bounds)
        if !badgeLabel.isHidden {
            visiblePath.append(UIBezierPath(roundedRect: badgeLabel.frame, cornerRadius: badgeLabel.layer.cornerRadius))
        }
        return visiblePath
    }

    private let restingOpacity: CGFloat

    private let badgeLabel: UILabel = {
        let badgeLabel = UILabel()
        badgeLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .bold)
        badgeLabel.textAlignment = .center
        badgeLabel.layer.cornerRadius = Metrics.badgeHeight / 2
        badgeLabel.layer.masksToBounds = true
        badgeLabel.isHidden = true
        return badgeLabel
    }()

    init(diameter: CGFloat, style: DiagnosticFloatingButtonStyle) {
        restingOpacity = style.opacity
        super.init(frame: CGRect(x: 0, y: 0, width: diameter, height: diameter))
        backgroundColor = style.backgroundColor
        tintColor = style.tintColor
        alpha = style.opacity
        layer.borderColor = style.borderColor?.cgColor
        layer.borderWidth = style.borderWidth
        layer.cornerRadius = diameter / 2
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 6
        layer.shadowOffset = CGSize(width: 0, height: 2)
        layer.shadowPath = UIBezierPath(ovalIn: bounds).cgPath
        let symbolConfiguration = UIImage.SymbolConfiguration(pointSize: Metrics.symbolPointSize, weight: .semibold)
        setImage(UIImage(systemName: "camera.fill", withConfiguration: symbolConfiguration), for: .normal)
        badgeLabel.backgroundColor = style.tintColor
        badgeLabel.textColor = style.backgroundColor
        addSubview(badgeLabel)
        accessibilityIdentifier = "diagnostic.screenshotButton"
        accessibilityLabel = "Take a screenshot"
        refreshBadge()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isHighlighted: Bool {
        didSet {
            transform = isHighlighted ? CGAffineTransform(scaleX: 0.92, y: 0.92) : .identity
        }
    }

    override var isEnabled: Bool {
        didSet {
            alpha = isEnabled ? restingOpacity : restingOpacity * Metrics.busyOpacityRatio
        }
    }

    private func refreshBadge() {
        badgeLabel.isHidden = screenshotCount == 0
        badgeLabel.text = screenshotCount > Metrics.maximumDisplayedCount ? "\(Metrics.maximumDisplayedCount)+" : "\(screenshotCount)"
        let badgeWidth = max(badgeLabel.intrinsicContentSize.width + Metrics.badgeHorizontalPadding * 2, Metrics.badgeHeight)
        badgeLabel.frame = CGRect(
            x: bounds.maxX + Metrics.badgeOverlap - badgeWidth,
            y: bounds.minY - Metrics.badgeOverlap,
            width: badgeWidth,
            height: Metrics.badgeHeight
        )
        accessibilityValue = screenshotCount == 1 ? "1 saved" : "\(screenshotCount) saved"
    }
}
