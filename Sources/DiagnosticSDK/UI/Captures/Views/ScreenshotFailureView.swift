import UIKit

final class ScreenshotFailureView: UIVisualEffectView {
    private static let padding: CGFloat = 14
    private static let maximumWidth: CGFloat = 360

    private let titleLabel = ScreenshotFailureView.makeLabel(textStyle: .headline, color: .label)
    private let reasonLabel = ScreenshotFailureView.makeLabel(textStyle: .footnote, color: .secondaryLabel)

    init() {
        super.init(effect: UIBlurEffect(style: .systemMaterial))
        layer.cornerRadius = Self.padding
        layer.cornerCurve = .continuous
        clipsToBounds = true

        let symbolView = UIImageView(image: UIImage(systemName: "exclamationmark.triangle.fill"))
        symbolView.tintColor = .systemOrange
        symbolView.setContentHuggingPriority(.required, for: .horizontal)
        symbolView.setContentCompressionResistancePriority(.required, for: .horizontal)
        let textStack = UIStackView(arrangedSubviews: [titleLabel, reasonLabel])
        textStack.axis = .vertical
        textStack.spacing = 2
        let contentStack = UIStackView(arrangedSubviews: [symbolView, textStack])
        contentStack.spacing = Self.padding
        contentStack.alignment = .center
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(contentStack)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(lessThanOrEqualToConstant: Self.maximumWidth),
            contentStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: Self.padding),
            contentStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -Self.padding),
            contentStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Self.padding),
            contentStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Self.padding)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func show(title: String, reason: String) {
        titleLabel.text = title
        reasonLabel.text = reason
    }

    private static func makeLabel(textStyle: UIFont.TextStyle, color: UIColor) -> UILabel {
        let label = UILabel()
        label.font = .preferredFont(forTextStyle: textStyle)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = color
        label.numberOfLines = 0
        return label
    }
}
