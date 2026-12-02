import SwiftUI
import UIKit

struct InteractionDiffPanes: UIViewRepresentable {
    let sectionDiff: InteractionSectionDiff
    let focus: InteractionDiffFocus?
    let topTitle: String
    let bottomTitle: String

    func makeUIView(context: Context) -> InteractionDiffPanesView {
        InteractionDiffPanesView()
    }

    func updateUIView(_ panesView: InteractionDiffPanesView, context: Context) {
        panesView.setTitles(top: topTitle, bottom: bottomTitle)
        panesView.show(sectionDiff, focusing: focus)
    }
}

final class InteractionDiffPanesView: UIView, UITableViewDataSource, UITableViewDelegate {
    private static let displayedLineCharacterLimit = 2_000
    private static let contentFont = UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .monospacedSystemFont(ofSize: 12, weight: .regular))
    private static let characterWidth = ("0" as NSString).size(withAttributes: [.font: contentFont]).width
    private static let rowHeight = ceil(contentFont.lineHeight) + 8
    private static let focusLeadingMargin: CGFloat = 48

    private let topPane = InteractionDiffPane(side: .top)
    private let bottomPane = InteractionDiffPane(side: .bottom)
    private var displayedSectionDiff: InteractionSectionDiff?
    private var appliedFocus: InteractionDiffFocus?
    private var pendingFocus: (rowIndex: Int, isAnimated: Bool)?
    private var lineNumberColumnWidth: CGFloat = 0
    private var isSynchronizingScroll = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemBackground
        let separator = UIView()
        separator.backgroundColor = .separator
        let paneStack = UIStackView(arrangedSubviews: [topPane, separator, bottomPane])
        paneStack.axis = .vertical
        paneStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(paneStack)
        NSLayoutConstraint.activate([
            paneStack.topAnchor.constraint(equalTo: topAnchor),
            paneStack.bottomAnchor.constraint(equalTo: bottomAnchor),
            paneStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            paneStack.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale),
            topPane.heightAnchor.constraint(equalTo: bottomPane.heightAnchor)
        ])
        for pane in [topPane, bottomPane] {
            pane.tableView.dataSource = self
            pane.tableView.delegate = self
            pane.tableView.rowHeight = Self.rowHeight
            pane.tableView.estimatedRowHeight = Self.rowHeight
            pane.horizontalScrollView.delegate = self
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setTitles(top topTitle: String, bottom bottomTitle: String) {
        topPane.setTitle(topTitle)
        bottomPane.setTitle(bottomTitle)
    }

    func show(_ sectionDiff: InteractionSectionDiff, focusing focus: InteractionDiffFocus?) {
        let isNewContent = sectionDiff != displayedSectionDiff
        if isNewContent {
            displayedSectionDiff = sectionDiff
            lineNumberColumnWidth = Self.lineNumberColumnWidth(for: sectionDiff.rows)
            let contentWidth = Self.contentWidth(for: sectionDiff.rows, lineNumberColumnWidth: lineNumberColumnWidth)
            for pane in [topPane, bottomPane] {
                pane.contentWidth = contentWidth
                pane.horizontalScrollView.contentOffset = .zero
                pane.tableView.reloadData()
                pane.tableView.contentOffset = .zero
            }
        }
        if let focus, isNewContent || focus != appliedFocus {
            appliedFocus = focus
            pendingFocus = (focus.rowIndex, !isNewContent)
            setNeedsLayout()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let pendingFocus, bounds.height > 0 else { return }
        self.pendingFocus = nil
        for pane in [topPane, bottomPane] {
            pane.layoutIfNeeded()
            pane.tableView.layoutIfNeeded()
        }
        scrollToRow(at: pendingFocus.rowIndex, animated: pendingFocus.isAnimated)
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        displayedSectionDiff?.rows.count ?? 0
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: InteractionDiffLineCell.reuseIdentifier, for: indexPath) as! InteractionDiffLineCell
        guard let row = displayedSectionDiff?.rows[indexPath.row] else { return cell }
        let side: InteractionDiffSide = tableView === topPane.tableView ? .top : .bottom
        cell.configure(
            line: side == .top ? row.newLine : row.oldLine,
            side: side,
            font: Self.contentFont,
            lineNumberColumnWidth: lineNumberColumnWidth,
            displayedCharacterLimit: Self.displayedLineCharacterLimit
        )
        return cell
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !isSynchronizingScroll else { return }
        isSynchronizingScroll = true
        defer { isSynchronizingScroll = false }
        switch scrollView {
        case topPane.tableView:
            bottomPane.tableView.contentOffset.y = scrollView.contentOffset.y
        case bottomPane.tableView:
            topPane.tableView.contentOffset.y = scrollView.contentOffset.y
        case topPane.horizontalScrollView:
            bottomPane.horizontalScrollView.contentOffset.x = scrollView.contentOffset.x
        case bottomPane.horizontalScrollView:
            topPane.horizontalScrollView.contentOffset.x = scrollView.contentOffset.x
        default:
            break
        }
    }

    private func scrollToRow(at rowIndex: Int, animated: Bool) {
        guard let rows = displayedSectionDiff?.rows, rows.indices.contains(rowIndex) else { return }
        let tableView = topPane.tableView
        let centeredOffset = CGFloat(rowIndex) * Self.rowHeight - (tableView.bounds.height - Self.rowHeight) / 2
        let maximumOffset = max(0, tableView.contentSize.height - tableView.bounds.height)
        tableView.setContentOffset(CGPoint(x: 0, y: min(max(0, centeredOffset), maximumOffset)), animated: animated)

        let changedCharacterLocation = rows[rowIndex].newLine?.changedCharacterRange?.location
            ?? rows[rowIndex].oldLine?.changedCharacterRange?.location
            ?? 0
        let horizontalScrollView = topPane.horizontalScrollView
        let changeX = InteractionDiffLineCell.textLeadingInset(lineNumberColumnWidth: lineNumberColumnWidth) + CGFloat(changedCharacterLocation) * Self.characterWidth
        let maximumHorizontalOffset = max(0, horizontalScrollView.contentSize.width - horizontalScrollView.bounds.width)
        let isChangeVisible = changeX < horizontalScrollView.bounds.width - Self.focusLeadingMargin
        let horizontalOffset = isChangeVisible ? 0 : min(changeX - Self.focusLeadingMargin, maximumHorizontalOffset)
        horizontalScrollView.setContentOffset(CGPoint(x: horizontalOffset, y: 0), animated: animated)
    }

    private static func lineNumberColumnWidth(for rows: [TextDiffRow]) -> CGFloat {
        let highestLineNumber = rows.reduce(0) { max($0, $1.oldLine?.lineNumber ?? 0, $1.newLine?.lineNumber ?? 0) }
        return CGFloat(max(String(highestLineNumber).count, 2)) * characterWidth
    }

    private static func contentWidth(for rows: [TextDiffRow], lineNumberColumnWidth: CGFloat) -> CGFloat {
        let longestLineLength = rows.reduce(0) { longestLength, row in
            max(longestLength, row.oldLine?.text.utf16.count ?? 0, row.newLine?.text.utf16.count ?? 0)
        }
        let displayedLength = min(longestLineLength, displayedLineCharacterLimit + 1)
        return InteractionDiffLineCell.textLeadingInset(lineNumberColumnWidth: lineNumberColumnWidth)
            + CGFloat(displayedLength) * characterWidth
            + InteractionDiffLineCell.textTrailingInset
    }
}

private final class InteractionDiffPane: UIView {
    let horizontalScrollView = UIScrollView()
    let tableView = UITableView(frame: .zero, style: .plain)
    var contentWidth: CGFloat = 0 {
        didSet { setNeedsLayout() }
    }

    private let side: InteractionDiffSide
    private let titleLabel = UILabel()
    private let header = UIStackView()

    init(side: InteractionDiffSide) {
        self.side = side
        super.init(frame: .zero)
        configureHeader()
        header.translatesAutoresizingMaskIntoConstraints = false
        horizontalScrollView.translatesAutoresizingMaskIntoConstraints = false
        horizontalScrollView.alwaysBounceHorizontal = false
        horizontalScrollView.showsHorizontalScrollIndicator = true
        horizontalScrollView.isDirectionalLockEnabled = true
        tableView.separatorStyle = .none
        tableView.allowsSelection = false
        tableView.backgroundColor = .systemBackground
        tableView.register(InteractionDiffLineCell.self, forCellReuseIdentifier: InteractionDiffLineCell.reuseIdentifier)
        horizontalScrollView.addSubview(tableView)
        addSubview(header)
        addSubview(horizontalScrollView)
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: topAnchor),
            header.leadingAnchor.constraint(equalTo: leadingAnchor),
            header.trailingAnchor.constraint(equalTo: trailingAnchor),
            horizontalScrollView.topAnchor.constraint(equalTo: header.bottomAnchor),
            horizontalScrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            horizontalScrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            horizontalScrollView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let visibleSize = horizontalScrollView.bounds.size
        let tableWidth = max(contentWidth, visibleSize.width)
        tableView.frame = CGRect(x: 0, y: 0, width: tableWidth, height: visibleSize.height)
        horizontalScrollView.contentSize = CGSize(width: tableWidth, height: visibleSize.height)
    }

    func setTitle(_ title: String) {
        titleLabel.text = title
        header.accessibilityLabel = "\(side.title): \(title)"
    }

    private func configureHeader() {
        let sideLabel = UILabel()
        sideLabel.text = side.badgeLetter
        sideLabel.font = .preferredFont(forTextStyle: .caption1).withWeight(.bold)
        sideLabel.textColor = .white
        sideLabel.textAlignment = .center
        sideLabel.backgroundColor = side.changeColor
        sideLabel.layer.cornerRadius = 9
        sideLabel.layer.masksToBounds = true
        sideLabel.widthAnchor.constraint(equalToConstant: 18).isActive = true
        sideLabel.heightAnchor.constraint(equalToConstant: 18).isActive = true
        titleLabel.font = .preferredFont(forTextStyle: .caption1).withWeight(.semibold)
        titleLabel.textColor = .secondaryLabel
        titleLabel.lineBreakMode = .byTruncatingMiddle
        for arrangedSubview in [sideLabel, titleLabel] {
            header.addArrangedSubview(arrangedSubview)
        }
        header.spacing = 8
        header.alignment = .center
        header.isLayoutMarginsRelativeArrangement = true
        header.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12)
        header.backgroundColor = .secondarySystemBackground
        header.isAccessibilityElement = true
        header.accessibilityTraits = .header
    }
}

private final class InteractionDiffLineCell: UITableViewCell {
    static let reuseIdentifier = "InteractionDiffLineCell"
    static let textTrailingInset: CGFloat = 16

    private static let horizontalInset: CGFloat = 8
    private static let columnSpacing: CGFloat = 6
    private static let markerWidth: CGFloat = 10

    private let lineNumberLabel = UILabel()
    private let markerLabel = UILabel()
    private let lineTextLabel = UILabel()
    private var lineNumberColumnWidth: CGFloat = 0

    static func textLeadingInset(lineNumberColumnWidth: CGFloat) -> CGFloat {
        horizontalInset + lineNumberColumnWidth + columnSpacing + markerWidth + columnSpacing
    }

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        lineNumberLabel.textAlignment = .right
        lineNumberLabel.textColor = .tertiaryLabel
        markerLabel.textAlignment = .center
        lineTextLabel.lineBreakMode = .byClipping
        for label in [lineNumberLabel, markerLabel, lineTextLabel] {
            contentView.addSubview(label)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let height = contentView.bounds.height
        lineNumberLabel.frame = CGRect(x: Self.horizontalInset, y: 0, width: lineNumberColumnWidth, height: height)
        markerLabel.frame = CGRect(x: lineNumberLabel.frame.maxX + Self.columnSpacing, y: 0, width: Self.markerWidth, height: height)
        let textX = Self.textLeadingInset(lineNumberColumnWidth: lineNumberColumnWidth)
        lineTextLabel.frame = CGRect(x: textX, y: 0, width: max(0, contentView.bounds.width - textX - Self.textTrailingInset), height: height)
    }

    func configure(
        line: TextDiffLine?,
        side: InteractionDiffSide,
        font: UIFont,
        lineNumberColumnWidth: CGFloat,
        displayedCharacterLimit: Int
    ) {
        self.lineNumberColumnWidth = lineNumberColumnWidth
        lineNumberLabel.font = font
        markerLabel.font = font
        setNeedsLayout()

        guard let line else {
            contentView.backgroundColor = .tertiarySystemFill
            lineNumberLabel.text = nil
            markerLabel.text = nil
            lineTextLabel.attributedText = nil
            accessibilityLabel = "No matching line in \(side.title.lowercased())"
            return
        }

        contentView.backgroundColor = line.isChanged ? side.changeColor.withAlphaComponent(0.12) : .clear
        lineNumberLabel.text = String(line.lineNumber)
        markerLabel.text = line.isChanged ? side.changeMarker : nil
        markerLabel.textColor = side.changeColor
        lineTextLabel.attributedText = Self.attributedText(
            of: line,
            side: side,
            font: font,
            displayedCharacterLimit: displayedCharacterLimit
        )
        accessibilityLabel = "Line \(line.lineNumber)\(line.isChanged ? ", changed" : ""): \(line.text)"
    }

    private static func attributedText(
        of line: TextDiffLine,
        side: InteractionDiffSide,
        font: UIFont,
        displayedCharacterLimit: Int
    ) -> NSAttributedString {
        let fullText = line.text as NSString
        let isTruncated = fullText.length > displayedCharacterLimit
        let displayedText = isTruncated
            ? fullText.substring(to: fullText.rangeOfComposedCharacterSequence(at: displayedCharacterLimit).location) + "…"
            : line.text
        let attributedText = NSMutableAttributedString(
            string: displayedText,
            attributes: [.font: font, .foregroundColor: UIColor.label]
        )
        if let changedCharacterRange = line.changedCharacterRange {
            let displayedRange = NSIntersectionRange(changedCharacterRange, NSRange(location: 0, length: attributedText.length))
            if displayedRange.length > 0 {
                attributedText.addAttribute(.backgroundColor, value: side.changeColor.withAlphaComponent(0.4), range: displayedRange)
            }
        }
        return attributedText
    }
}

private extension UIFont {
    func withWeight(_ weight: UIFont.Weight) -> UIFont {
        UIFont.systemFont(ofSize: pointSize, weight: weight)
    }
}
