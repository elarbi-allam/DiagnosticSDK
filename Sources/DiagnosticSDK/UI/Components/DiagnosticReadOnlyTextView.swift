import SwiftUI
import UIKit

struct DiagnosticReadOnlyTextView: UIViewRepresentable {
    private static let contentInset: CGFloat = 16

    let attributedText: NSAttributedString
    var searchMatchRanges: [NSRange] = []
    var currentSearchMatchRange: NSRange?

    func makeCoordinator() -> DiagnosticTextViewCoordinator {
        DiagnosticTextViewCoordinator()
    }

    func makeUIView(context: Context) -> DiagnosticSelectableTextView {
        let textView = context.coordinator.makeTextView(textViewClass: DiagnosticSelectableTextView.self)
        textView.layoutManager.allowsNonContiguousLayout = true
        textView.isScrollEnabled = true
        textView.alwaysBounceVertical = true
        textView.backgroundColor = .systemBackground
        textView.textContainerInset = UIEdgeInsets(
            top: Self.contentInset,
            left: Self.contentInset,
            bottom: Self.contentInset,
            right: Self.contentInset
        )
        return textView
    }

    func updateUIView(_ textView: DiagnosticSelectableTextView, context: Context) {
        context.coordinator.display(attributedText)
        context.coordinator.highlight(searchMatchRanges, currentMatchRange: currentSearchMatchRange, in: textView)
    }
}

struct DiagnosticSelectableText: View {
    let attributedText: NSAttributedString
    var maximumLineCount = 0

    @State private var measuredHeight: CGFloat = 0

    var body: some View {
        if #available(iOS 16.0, *) {
            selfSizingTextView
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            selfSizingTextView
                .frame(height: max(measuredHeight, 1))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var selfSizingTextView: some View {
        DiagnosticSelfSizingTextView(
            attributedText: attributedText,
            maximumLineCount: maximumLineCount,
            onHeightChange: { height in
                if abs(height - measuredHeight) > 0.5 {
                    measuredHeight = height
                }
            }
        )
    }
}

private struct DiagnosticSelfSizingTextView: UIViewRepresentable {
    let attributedText: NSAttributedString
    let maximumLineCount: Int
    let onHeightChange: (CGFloat) -> Void

    func makeCoordinator() -> DiagnosticTextViewCoordinator {
        DiagnosticTextViewCoordinator()
    }

    func makeUIView(context: Context) -> SelfSizingTextView {
        let textView = context.coordinator.makeTextView(textViewClass: SelfSizingTextView.self)
        textView.isScrollEnabled = false
        textView.backgroundColor = .clear
        textView.textContainerInset = .zero
        textView.textContainer.lineBreakMode = .byTruncatingTail
        textView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return textView
    }

    func updateUIView(_ textView: SelfSizingTextView, context: Context) {
        textView.textContainer.maximumNumberOfLines = maximumLineCount
        textView.onHeightChange = { height in
            DispatchQueue.main.async { onHeightChange(height) }
        }
        context.coordinator.display(attributedText)
        textView.reportHeightIfNeeded()
    }

    @available(iOS 16.0, *)
    func sizeThatFits(_ proposal: ProposedViewSize, uiView textView: SelfSizingTextView, context: Context) -> CGSize? {
        guard let proposedWidth = proposal.width, proposedWidth > 0, proposedWidth.isFinite else { return nil }
        textView.textContainer.maximumNumberOfLines = maximumLineCount
        context.coordinator.display(attributedText)
        return CGSize(width: proposedWidth, height: context.coordinator.fittingHeight(of: textView, width: proposedWidth))
    }
}

class DiagnosticSelectableTextView: UITextView, UIGestureRecognizerDelegate {
    private var outsideTapRecognizer: UITapGestureRecognizer?

    override func becomeFirstResponder() -> Bool {
        let didBecomeFirstResponder = super.becomeFirstResponder()
        if didBecomeFirstResponder {
            installOutsideTapRecognizer()
        }
        return didBecomeFirstResponder
    }

    override func resignFirstResponder() -> Bool {
        removeOutsideTapRecognizer()
        return super.resignFirstResponder()
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        if newWindow == nil {
            removeOutsideTapRecognizer()
        }
        super.willMove(toWindow: newWindow)
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        action == #selector(copy(_:))
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }

    private func installOutsideTapRecognizer() {
        guard outsideTapRecognizer == nil, let window else { return }
        let tapRecognizer = UITapGestureRecognizer(target: self, action: #selector(handleOutsideTap(_:)))
        tapRecognizer.cancelsTouchesInView = false
        tapRecognizer.delegate = self
        window.addGestureRecognizer(tapRecognizer)
        outsideTapRecognizer = tapRecognizer
    }

    private func removeOutsideTapRecognizer() {
        guard let outsideTapRecognizer else { return }
        outsideTapRecognizer.view?.removeGestureRecognizer(outsideTapRecognizer)
        self.outsideTapRecognizer = nil
    }

    @objc private func handleOutsideTap(_ tapRecognizer: UITapGestureRecognizer) {
        guard !bounds.contains(tapRecognizer.location(in: self)) else { return }
        DispatchQueue.main.async { [weak self] in
            self?.selectedTextRange = nil
            _ = self?.resignFirstResponder()
        }
    }
}

final class SelfSizingTextView: DiagnosticSelectableTextView {
    var onHeightChange: ((CGFloat) -> Void)?
    private var reportedHeight: CGFloat = -1
    private var reportedWidth: CGFloat = -1

    override func layoutSubviews() {
        super.layoutSubviews()
        reportHeightIfNeeded()
    }

    func reportHeightIfNeeded() {
        guard bounds.width > 0 else { return }
        let fittingHeight = ceil(sizeThatFits(CGSize(width: bounds.width, height: .greatestFiniteMagnitude)).height)
        guard fittingHeight != reportedHeight || bounds.width != reportedWidth else { return }
        reportedHeight = fittingHeight
        reportedWidth = bounds.width
        onHeightChange?(fittingHeight)
    }
}

final class DiagnosticTextViewCoordinator {
    private let textStorage = NSTextStorage()
    private let layoutManager = DiagnosticJSONGuideLayoutManager()
    private var displayedText: NSAttributedString?
    private var cachedFittingHeight: DiagnosticTextFittingHeight?
    private var highlightedMatchRanges: [NSRange] = []
    private var highlightedCurrentMatchRange: NSRange?

    func makeTextView<TextView: UITextView>(textViewClass: TextView.Type) -> TextView {
        textStorage.addLayoutManager(layoutManager)
        let textContainer = NSTextContainer(size: .zero)
        textContainer.widthTracksTextView = true
        textContainer.lineFragmentPadding = 0
        layoutManager.addTextContainer(textContainer)

        let textView = TextView(frame: .zero, textContainer: textContainer)
        textView.isEditable = false
        textView.isSelectable = true
        textView.dataDetectorTypes = []
        return textView
    }

    func display(_ attributedText: NSAttributedString) {
        guard displayedText !== attributedText, displayedText?.isEqual(to: attributedText) != true else { return }
        displayedText = attributedText
        cachedFittingHeight = nil
        textStorage.setAttributedString(attributedText)
        highlightedMatchRanges = []
        highlightedCurrentMatchRange = nil
    }

    func fittingHeight(of textView: UITextView, width: CGFloat) -> CGFloat {
        let maximumLineCount = textView.textContainer.maximumNumberOfLines
        if let cachedFittingHeight, cachedFittingHeight.width == width, cachedFittingHeight.maximumLineCount == maximumLineCount {
            return cachedFittingHeight.height
        }
        let height = ceil(textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
        cachedFittingHeight = DiagnosticTextFittingHeight(width: width, maximumLineCount: maximumLineCount, height: height)
        return height
    }

    func highlight(_ matchRanges: [NSRange], currentMatchRange: NSRange?, in textView: UITextView) {
        guard matchRanges != highlightedMatchRanges || currentMatchRange != highlightedCurrentMatchRange else { return }
        let textLength = textStorage.length
        layoutManager.searchMatchRanges = matchRanges.filter { NSMaxRange($0) <= textLength }
        layoutManager.currentSearchMatchRange = currentMatchRange
        textView.setNeedsDisplay()
        textView.subviews.forEach { $0.setNeedsDisplay() }
        if let currentMatchRange, currentMatchRange != highlightedCurrentMatchRange, NSMaxRange(currentMatchRange) <= textLength {
            textView.scrollRangeToVisible(currentMatchRange)
        }
        highlightedMatchRanges = matchRanges
        highlightedCurrentMatchRange = currentMatchRange
    }
}

private struct DiagnosticTextFittingHeight {
    let width: CGFloat
    let maximumLineCount: Int
    let height: CGFloat
}
