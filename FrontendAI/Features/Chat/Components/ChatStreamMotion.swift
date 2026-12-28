import SwiftUI
import UIKit

/// Ease only the actual viewport displacement, including the bottom alignment of a
/// short conversation. Additive animations preserve the motion of preceding lines
/// without keeping SwiftUI's layout engine busy between chunks.
@MainActor
final class ChatStreamMotion {
    private weak var content: UIView?
    private weak var marker: ChatScrollMarker.Marker?
    private var scrollView: UIScrollView? { content?.superview as? UIScrollView }

    fileprivate func attach(_ marker: ChatScrollMarker.Marker, content: UIView) {
        if self.content !== content { cancel() }
        self.marker = marker
        self.content = content
    }

    fileprivate func detach(_ marker: ChatScrollMarker.Marker) {
        guard self.marker === marker else { return }
        cancel()
        self.content = nil
        self.marker = nil
    }

    var isTracking: Bool { scrollView?.isTracking == true }
    var hasCapturedTouch: Bool { heldDistance != nil }
    private var heldDistance: CGFloat?
    private let prefix = "chat.streaming.follow."
    private var sequence = 0

    /// Once the real viewport is available, a point stored in ScrollPosition can
    /// be reapplied during a touch. Use a single bounded adjustment instead.
    func moveViewport(by distance: CGFloat) -> Bool {
        guard let scrollView, scrollView.window != nil else { return false }
        guard !isTracking, !hasCapturedTouch, !scrollView.isDragging, !scrollView.isDecelerating else { return true }
        let minimum = -scrollView.adjustedContentInset.top
        let maximum = scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom
        guard maximum > minimum else { return true }
        let y = min(maximum, max(minimum, scrollView.contentOffset.y + distance))
        if abs(y - scrollView.contentOffset.y) > 0.5 {
            scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: y), animated: false)
        }
        return true
    }

    func compensate(_ delta: CGFloat) {
        guard let scrollView, let content, !hasCapturedTouch, !scrollView.isTracking, !scrollView.isDragging, !scrollView.isDecelerating,
              delta.isFinite, abs(delta) > 0.5 else { return }
        // Moving the viewport also displaces the native edge blur underneath
        // the navigation bar and composer. Only translate the message host.
        let movement = CABasicAnimation(keyPath: "transform.translation.y")
        movement.isAdditive = true
        movement.fromValue = -delta
        movement.toValue = 0
        movement.duration = 0.34
        movement.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        sequence += 1
        content.layer.add(movement, forKey: prefix + String(sequence))
    }

    /// Begin dragging at the visible position, even if a fast stream has already
    /// moved the underlying content offset several screens ahead.
    func holdPosition(whileFollowing: Bool = false) {
        // A packet can arrive between touch-down and the start of the pan,
        // even if the previous animation has already finished.
        guard !hasCapturedTouch, let scrollView, let layer = content?.layer,
              whileFollowing || layer.animationKeys()?.contains(where: { $0.hasPrefix(prefix) }) == true else { return }
        let minimum = -scrollView.adjustedContentInset.top
        let maximum = scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom
        guard maximum > minimum else { return }
        let shift = (layer.presentation()?.transform.m42 ?? layer.transform.m42) - layer.transform.m42
        let visible = (scrollView.layer.presentation()?.bounds.minY ?? scrollView.contentOffset.y) - shift
        let position = min(maximum, max(minimum, visible))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cancel()
        heldDistance = maximum - position
        scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: position), animated: false)
        CATransaction.commit()
    }

    func releasePosition(bottomThreshold: CGFloat) -> Bool {
        defer { heldDistance = nil }
        return (heldDistance ?? 0) > bottomThreshold
    }

    func endTouch() {
        // A brief tap may never enter SwiftUI's tracking phase.
        if scrollView?.isDragging != true { heldDistance = nil }
    }

    func cancel() {
        heldDistance = nil
        guard let layer = content?.layer else { return }
        for key in layer.animationKeys() ?? [] where key.hasPrefix(prefix) {
            layer.removeAnimation(forKey: key)
        }
    }
}

struct ChatScrollMarker: UIViewRepresentable {
    let motion: ChatStreamMotion
    let followsStream: Bool
    let releaseTarget: () -> Void

    func makeUIView(context: Context) -> Marker {
        let marker = Marker()
        marker.isUserInteractionEnabled = false
        marker.motion = motion
        return marker
    }

    func updateUIView(_ uiView: Marker, context: Context) {
        uiView.touchObserver.followsStream = followsStream
        uiView.touchObserver.releaseTarget = releaseTarget
    }

    final class Marker: UIView {
        weak var motion: ChatStreamMotion?
        fileprivate let touchObserver = TouchObserver()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            touchObserver.view?.removeGestureRecognizer(touchObserver)
            motion?.detach(self)
            guard window != nil else { return }
            var content: UIView = self
            while let view = content.superview {
                if let scroll = view as? UIScrollView {
                    motion?.attach(self, content: content)
                    touchObserver.motion = motion
                    touchObserver.cancelsTouchesInView = false
                    touchObserver.delaysTouchesBegan = false
                    touchObserver.delaysTouchesEnded = false
                    scroll.addGestureRecognizer(touchObserver)
                    return
                }
                content = view
            }
        }
    }

    /// Sample before the pan recognizer establishes its drag origin. Never
    /// recognize or delay a touch destined for the scroll view, a link or a button.
    fileprivate final class TouchObserver: UIGestureRecognizer {
        weak var motion: ChatStreamMotion?
        var followsStream = false
        var releaseTarget: (() -> Void)?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            motion?.holdPosition(whileFollowing: followsStream)
            if motion?.hasCapturedTouch == true { releaseTarget?() }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            motion?.endTouch()
            state = .failed
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
            motion?.endTouch()
            state = .failed
        }

        override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    }
}
