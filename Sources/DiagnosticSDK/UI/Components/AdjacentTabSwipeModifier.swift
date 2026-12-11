import SwiftUI
import UIKit

private enum AdjacentTabSwipeMetrics {
    static let minimumDistance: CGFloat = 40
    static let horizontalDominanceRatio: CGFloat = 2
    static let screenEdgeBackGestureWidth: CGFloat = 24
    static let maximumFollowDistance: CGFloat = 56
    static let maximumFollowDistanceWithoutAdjacentTab: CGFloat = 24
    static let entranceDistance: CGFloat = 64
    static let settleAnimation = Animation.spring(response: 0.32, dampingFraction: 0.86)
    static let reducedMotionSettleAnimation = Animation.easeInOut(duration: 0.2)
}

private struct AdjacentTabSwipeModifier<Tab: Hashable>: ViewModifier {
    private enum SwipeAxis {
        case horizontal
        case vertical
    }

    @Binding var selection: Tab
    let tabs: [Tab]

    @Environment(\.accessibilityReduceMotion) private var isReduceMotionEnabled
    @State private var settledSelection: Tab
    @State private var followedSwipeOffset: CGFloat = 0
    @State private var lockedSwipeAxis: SwipeAxis?

    init(selection: Binding<Tab>, tabs: [Tab]) {
        _selection = selection
        self.tabs = tabs
        _settledSelection = State(initialValue: selection.wrappedValue)
    }

    func body(content: Content) -> some View {
        content
            .offset(x: horizontalOffset)
            .opacity(enteringDirection == nil ? 1 : 0)
            .simultaneousGesture(
                DragGesture(minimumDistance: AdjacentTabSwipeMetrics.minimumDistance)
                    .onChanged(followSwipe)
                    .onEnded(finishSwipe)
            )
            .background(ContentBackSwipeAvailability(isEnabled: selection == tabs.first))
            .onChange(of: selection) { newSelection in
                withAnimation(settleAnimation) {
                    settledSelection = newSelection
                }
            }
    }

    private var settleAnimation: Animation {
        isReduceMotionEnabled ? AdjacentTabSwipeMetrics.reducedMotionSettleAnimation : AdjacentTabSwipeMetrics.settleAnimation
    }

    private var enteringDirection: CGFloat? {
        guard
            settledSelection != selection,
            let settledIndex = tabs.firstIndex(of: settledSelection),
            let selectedIndex = tabs.firstIndex(of: selection)
        else { return nil }
        return selectedIndex > settledIndex ? 1 : -1
    }

    private var horizontalOffset: CGFloat {
        guard !isReduceMotionEnabled else { return 0 }
        return enteringDirection.map { $0 * AdjacentTabSwipeMetrics.entranceDistance } ?? followedSwipeOffset
    }

    private func followSwipe(_ swipe: DragGesture.Value) {
        if lockedSwipeAxis == nil {
            lockedSwipeAxis = isHorizontalSwipe(swipe) ? .horizontal : .vertical
        }
        guard lockedSwipeAxis == .horizontal, !isReduceMotionEnabled else { return }
        let distanceBeyondMinimum = max(abs(swipe.translation.width) - AdjacentTabSwipeMetrics.minimumDistance, 0)
        let translationBeyondMinimumDistance = copysign(distanceBeyondMinimum, swipe.translation.width)
        followedSwipeOffset = resistedOffset(forTranslation: translationBeyondMinimumDistance)
    }

    private func finishSwipe(_ swipe: DragGesture.Value) {
        defer { lockedSwipeAxis = nil }
        guard lockedSwipeAxis == .horizontal, let adjacentTab = adjacentTab(towards: swipe.translation.width) else {
            withAnimation(settleAnimation) {
                followedSwipeOffset = 0
            }
            return
        }
        UISelectionFeedbackGenerator().selectionChanged()
        followedSwipeOffset = 0
        selection = adjacentTab
    }

    private func isHorizontalSwipe(_ swipe: DragGesture.Value) -> Bool {
        abs(swipe.translation.width) > abs(swipe.translation.height) * AdjacentTabSwipeMetrics.horizontalDominanceRatio
            && swipe.startLocation.x > AdjacentTabSwipeMetrics.screenEdgeBackGestureWidth
    }

    private func adjacentTab(towards horizontalTranslation: CGFloat) -> Tab? {
        guard let selectedIndex = tabs.firstIndex(of: selection) else { return nil }
        let adjacentIndex = selectedIndex + (horizontalTranslation < 0 ? 1 : -1)
        return tabs.indices.contains(adjacentIndex) ? tabs[adjacentIndex] : nil
    }

    private func resistedOffset(forTranslation horizontalTranslation: CGFloat) -> CGFloat {
        let maximumDistance = adjacentTab(towards: horizontalTranslation) == nil
            ? AdjacentTabSwipeMetrics.maximumFollowDistanceWithoutAdjacentTab
            : AdjacentTabSwipeMetrics.maximumFollowDistance
        let resistedDistance = maximumDistance * (1 - exp(-abs(horizontalTranslation) / maximumDistance))
        return horizontalTranslation < 0 ? -resistedDistance : resistedDistance
    }
}

private struct ContentBackSwipeAvailability: UIViewControllerRepresentable {
    let isEnabled: Bool

    func makeUIViewController(context: Context) -> ContentBackSwipeAvailabilityController {
        ContentBackSwipeAvailabilityController()
    }

    func updateUIViewController(_ controller: ContentBackSwipeAvailabilityController, context: Context) {
        controller.isContentBackSwipeEnabled = isEnabled
    }

    static func dismantleUIViewController(_ controller: ContentBackSwipeAvailabilityController, coordinator: ()) {
        controller.restoreContentBackSwipe()
    }
}

private final class ContentBackSwipeAvailabilityController: UIViewController {
    var isContentBackSwipeEnabled = true {
        didSet { setContentBackSwipeEnabled(isContentBackSwipeEnabled) }
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        setContentBackSwipeEnabled(isContentBackSwipeEnabled)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        setContentBackSwipeEnabled(isContentBackSwipeEnabled)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        restoreContentBackSwipe()
    }

    func restoreContentBackSwipe() {
        setContentBackSwipeEnabled(true)
    }

    private func setContentBackSwipeEnabled(_ isEnabled: Bool) {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            navigationController?.interactiveContentPopGestureRecognizer?.isEnabled = isEnabled
        }
        #endif
    }
}

extension View {
    func selectsAdjacentTabOnHorizontalSwipe<Tab: Hashable>(_ selection: Binding<Tab>, among tabs: [Tab]) -> some View {
        modifier(AdjacentTabSwipeModifier(selection: selection, tabs: tabs))
    }
}
