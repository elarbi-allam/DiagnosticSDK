import SwiftUI
import UIKit

struct ScreenshotSlideGestureView: UIViewRepresentable {
    let isEnabled: Bool
    let onBegin: (CGPoint) -> Void
    let onMove: (CGPoint) -> Void
    let onEnd: () -> Void

    func makeUIView(context: Context) -> ScreenshotSlideTrackingView {
        ScreenshotSlideTrackingView()
    }

    func updateUIView(_ trackingView: ScreenshotSlideTrackingView, context: Context) {
        trackingView.onBegin = onBegin
        trackingView.onMove = onMove
        trackingView.onEnd = onEnd
        trackingView.isSlideEnabled = isEnabled
    }

    static func dismantleUIView(_ trackingView: ScreenshotSlideTrackingView, coordinator: ()) {
        trackingView.detachFromScrollView()
    }
}

final class ScreenshotSlideTrackingView: UIView, UIGestureRecognizerDelegate {
    private static let autoscrollZoneHeight: CGFloat = 90
    private static let maximumAutoscrollStep: CGFloat = 12

    var onBegin: ((CGPoint) -> Void)?
    var onMove: ((CGPoint) -> Void)?
    var onEnd: (() -> Void)?
    var isSlideEnabled = false {
        didSet { slideRecognizer.isEnabled = isSlideEnabled }
    }

    private weak var scrollView: UIScrollView?
    private var autoscrollLink: CADisplayLink?
    private lazy var slideRecognizer: UIPanGestureRecognizer = {
        let slideRecognizer = UIPanGestureRecognizer(target: self, action: #selector(handleSlide))
        slideRecognizer.maximumNumberOfTouches = 1
        slideRecognizer.isEnabled = false
        slideRecognizer.delegate = self
        return slideRecognizer
    }()

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, scrollView == nil else { return }
        let enclosingScrollView = sequence(first: self as UIView, next: \.superview).lazy.compactMap { $0 as? UIScrollView }.first
        enclosingScrollView?.addGestureRecognizer(slideRecognizer)
        enclosingScrollView?.panGestureRecognizer.require(toFail: slideRecognizer)
        scrollView = enclosingScrollView
    }

    func detachFromScrollView() {
        stopAutoscroll()
        scrollView?.removeGestureRecognizer(slideRecognizer)
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        let velocity = slideRecognizer.velocity(in: self)
        return abs(velocity.x) > abs(velocity.y)
    }

    @objc private func handleSlide() {
        switch slideRecognizer.state {
        case .began:
            let translation = slideRecognizer.translation(in: self)
            let location = slideRecognizer.location(in: self)
            onBegin?(CGPoint(x: location.x - translation.x, y: location.y - translation.y))
            onMove?(location)
            startAutoscroll()
        case .changed:
            onMove?(slideRecognizer.location(in: self))
        case .ended, .cancelled, .failed:
            stopAutoscroll()
            onEnd?()
        default:
            break
        }
    }

    private func startAutoscroll() {
        let autoscrollLink = CADisplayLink(target: self, selector: #selector(autoscroll))
        autoscrollLink.add(to: .main, forMode: .common)
        self.autoscrollLink = autoscrollLink
    }

    private func stopAutoscroll() {
        autoscrollLink?.invalidate()
        autoscrollLink = nil
    }

    @objc private func autoscroll() {
        guard let scrollView else { return }
        let visibleFrame = scrollView.bounds.inset(by: scrollView.adjustedContentInset)
        let fingerY = slideRecognizer.location(in: scrollView).y
        let distanceAbove = max(visibleFrame.minY + Self.autoscrollZoneHeight - fingerY, 0)
        let distanceBelow = max(fingerY - visibleFrame.maxY + Self.autoscrollZoneHeight, 0)
        let intensity = min(max(distanceBelow - distanceAbove, -Self.autoscrollZoneHeight), Self.autoscrollZoneHeight) / Self.autoscrollZoneHeight
        guard intensity != 0 else { return }
        let minimumOffset = -scrollView.adjustedContentInset.top
        let maximumOffset = max(scrollView.contentSize.height + scrollView.adjustedContentInset.bottom - scrollView.bounds.height, minimumOffset)
        let targetOffset = scrollView.contentOffset.y + intensity * Self.maximumAutoscrollStep
        scrollView.contentOffset.y = min(max(targetOffset, minimumOffset), maximumOffset)
        onMove?(slideRecognizer.location(in: self))
    }
}
