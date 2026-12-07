import UIKit

final class DiagnosticFloatingButtonHideTargetView: UIView {

    private enum Metrics {
        static let circleDiameter: CGFloat = 56
        static let labelSpacing: CGFloat = 6
        static let labelHeight: CGFloat = 18
        static let hintHeight: CGFloat = 16
        static let hintSpacing: CGFloat = 2
        static let hintHorizontalInset: CGFloat = 24
        static let bottomSpacing: CGFloat = 12
        static let backdropHeight: CGFloat = 220
        static let highlightedScale: CGFloat = 1.18
    }

    private enum Appearance {
        static let backdropColors = [
            UIColor.black.withAlphaComponent(0),
            UIColor.black.withAlphaComponent(0.45),
            UIColor.black.withAlphaComponent(0.78)
        ]
        static let backdropLocations: [NSNumber] = [0, 0.5, 1]
        static let restingCircleColor = UIColor.white.withAlphaComponent(0.18)
        static let highlightedCircleColor = UIColor.systemRed
    }

    private let backdropLayer = CAGradientLayer()
    private let circleView = UIView()
    private let iconView = UIImageView(image: UIImage(
        systemName: "eye.slash.fill",
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)
    ))
    private let titleLabel = UILabel()
    private let hintLabel = UILabel()

    private(set) var isHighlighted = false

    static func preferredHeight(bottomSafeAreaInset: CGFloat) -> CGFloat {
        Metrics.backdropHeight + bottomSafeAreaInset
    }

    var circleCenterInSuperview: CGPoint {
        CGPoint(x: frame.minX + circleView.center.x, y: frame.minY + circleView.center.y)
    }

    var activationRadius: CGFloat {
        Metrics.circleDiameter
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        alpha = 0
        isAccessibilityElement = false

        backdropLayer.colors = Appearance.backdropColors.map(\.cgColor)
        backdropLayer.locations = Appearance.backdropLocations
        layer.addSublayer(backdropLayer)

        circleView.backgroundColor = Appearance.restingCircleColor
        circleView.layer.cornerRadius = Metrics.circleDiameter / 2
        circleView.layer.borderColor = UIColor.white.withAlphaComponent(0.85).cgColor
        circleView.layer.borderWidth = 1.5
        addSubview(circleView)

        iconView.tintColor = .white
        iconView.contentMode = .center
        circleView.addSubview(iconView)

        titleLabel.text = "Hide"
        titleLabel.font = .preferredFont(forTextStyle: .caption1).withBoldWeight()
        titleLabel.textColor = .white
        titleLabel.textAlignment = .center
        addSubview(titleLabel)

        hintLabel.font = .preferredFont(forTextStyle: .caption2)
        hintLabel.textColor = UIColor.white.withAlphaComponent(0.85)
        hintLabel.textAlignment = .center
        hintLabel.adjustsFontSizeToFitWidth = true
        hintLabel.minimumScaleFactor = 0.8
        addSubview(hintLabel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdropLayer.frame = bounds
        CATransaction.commit()

        let hintMinY = bounds.maxY - safeAreaInsets.bottom - Metrics.bottomSpacing - Metrics.hintHeight
        hintLabel.frame = CGRect(
            x: Metrics.hintHorizontalInset,
            y: hintMinY,
            width: bounds.width - Metrics.hintHorizontalInset * 2,
            height: Metrics.hintHeight
        )
        let labelMinY = hintMinY - Metrics.hintSpacing - Metrics.labelHeight
        titleLabel.frame = CGRect(x: 0, y: labelMinY, width: bounds.width, height: Metrics.labelHeight)
        circleView.bounds = CGRect(x: 0, y: 0, width: Metrics.circleDiameter, height: Metrics.circleDiameter)
        circleView.center = CGPoint(x: bounds.midX, y: labelMinY - Metrics.labelSpacing - Metrics.circleDiameter / 2)
        iconView.frame = circleView.bounds
    }

    func setHint(_ hint: String) {
        hintLabel.text = hint
    }

    func setVisible(_ isVisible: Bool) {
        if !isVisible {
            setHighlighted(false)
        }
        UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
            self.alpha = isVisible ? 1 : 0
        }
    }

    func setHighlighted(_ isHighlighted: Bool) {
        guard isHighlighted != self.isHighlighted else { return }
        self.isHighlighted = isHighlighted
        UIView.animate(withDuration: 0.18, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
            self.circleView.transform = isHighlighted ? CGAffineTransform(scaleX: Metrics.highlightedScale, y: Metrics.highlightedScale) : .identity
            self.circleView.backgroundColor = isHighlighted ? Appearance.highlightedCircleColor : Appearance.restingCircleColor
        }
    }
}

private extension UIFont {
    func withBoldWeight() -> UIFont {
        fontDescriptor.withSymbolicTraits(.traitBold).map { UIFont(descriptor: $0, size: 0) } ?? self
    }
}
