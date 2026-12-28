import SwiftUI
import UIKit

/// A swipe can reach the top while the finger is down or shortly after lift-off.
struct CharacterAvatarPull {
    enum Target { case expand, collapse, scroll }

    let start: CGFloat
    let expanded: Bool
    let distance: CGFloat

    private let trigger: CGFloat = 32

    // Keep the portrait round up to the trigger. Once open, give the finger
    // room to move back without repeatedly toggling at the same boundary.
    func showsPhoto(at offset: CGFloat, revealed: Bool) -> Bool {
        if expanded {
            // A second touch may interrupt the opening before it settles.
            let travel = offset - max(-distance, start)
            return offset < 0 && travel < (revealed ? min(18, distance * 0.4) : 5)
        }
        if revealed { return offset < -10 }
        return offset <= -trigger && offset <= start - 4
    }

    func target(at offset: CGFloat, velocity: CGFloat, revealed: Bool, cancelled: Bool,
                panDuration: TimeInterval = .infinity) -> Target {
        if cancelled { return expanded && offset < 0 ? .expand : .scroll }
        if expanded {
            if offset >= 0 || velocity < -350 { return .scroll }
            return showsPhoto(at: offset, revealed: revealed) ? .expand : .collapse
        }
        guard velocity > -350 else { return .scroll }
        // A very short swipe may be delivered in just one or two updates.
        // UIKit then underestimates lift-off speed. Only allow the lighter
        // trigger at rest at the top, never during a bounce or a held drag.
        if abs(start) <= 0.5, offset <= 0.5, panDuration < 0.075, velocity >= 240 {
            return .expand
        }
        // A short flick can end before UIKit publishes any overscroll.
        // Count only new travel, not the previous bounce, and look 110 ms ahead.
        let flick = velocity >= 300 && min(0, start) - offset + velocity * 0.11 >= trigger
        return flick || showsPhoto(at: offset, revealed: revealed) ? .expand : .scroll
    }
}

/// The portrait occupies space above the normal top of the list. UIKit owns
/// the whole vertical gesture, including bouncing and deceleration.
@MainActor
@Observable
final class CharacterAvatarScroll: NSObject {
    private enum Destination { case photo, list }

    @ObservationIgnored private(set) var offset: CGFloat = 0
    private(set) var revealed = false
    // Sample the speed at the trigger so the opening keeps its timing even
    // when the finger has already lifted by the first rendered frame.
    @ObservationIgnored private(set) var isFlick = false
    @ObservationIgnored private var extra: CGFloat = 0
    @ObservationIgnored private weak var list: UIScrollView?
    @ObservationIgnored private weak var marker: UIView?
    @ObservationIgnored private var positionObservation: NSKeyValueObservation?
    @ObservationIgnored weak var surface: UIView?
    @ObservationIgnored private var pull: CharacterAvatarPull?
    @ObservationIgnored private var panStartTime: CFTimeInterval = 0
    @ObservationIgnored private var destination: Destination?
    @ObservationIgnored var reduceMotion = false
    @ObservationIgnored var hasPhoto = false

    private var hasInset: Bool { extra > 0 }

    var width: CGFloat { list?.bounds.width ?? 0 }

    private var distance: CGFloat {
        hasInset ? extra : min(220, max(42, width - 328))
    }

    func contains(_ point: CGPoint) -> Bool {
        guard revealed, let marker, let window = marker.window else { return false }
        return point.y < marker.convert(marker.bounds, to: window).maxY
    }

    func rowFrame(in view: UIView) -> CGRect? {
        guard let marker, marker.window != nil, marker.window === view.window else { return nil }
        return marker.convert(marker.bounds, to: view)
    }

    func acceptsPhotoTap(at point: CGPoint) -> Bool {
        // SwiftUI can deliver a simultaneous tap as UIKit ends a short flick.
        // Only open the viewer if this touch did not scroll the profile.
        guard let list, !list.isDragging, !list.isDecelerating else { return false }
        let state = list.panGestureRecognizer.state
        return (state == .possible || state == .failed) && contains(point)
    }

    fileprivate func attach(_ scroll: UIScrollView, marker: UIView) {
        self.marker = marker
        guard list !== scroll else { return }
        list?.panGestureRecognizer.removeTarget(self, action: #selector(pan(_:)))
        list = scroll
        // Move the overlay in the scroll view's own update, including deceleration.
        // Publishing each offset to SwiftUI would add another layout pass.
        positionObservation = scroll.observe(\.contentOffset) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.scrolled() }
        }
        if hasInset {
            scroll.contentInset.top += extra
            scroll.contentOffset.y = -scroll.adjustedContentInset.top
        }
        scroll.panGestureRecognizer.addTarget(self, action: #selector(pan(_:)))
        scrolled()
    }

    private func position(_ scroll: UIScrollView) -> CGFloat {
        scroll.contentOffset.y + scroll.adjustedContentInset.top - extra
    }

    func scrolled() {
        guard let list else { return }
        let y = position(list)
        offset = min(130, y)
        if let pull {
            revealed = pull.showsPhoto(at: y, revealed: revealed)
        } else if destination == .photo && y <= 0.5 {
            revealed = true
        } else if destination == .list && y >= -0.5 {
            finishCollapse(in: list)
        }
        surface?.setNeedsLayout()
    }

    func settled() {
        guard pull == nil, let destination, let list else { return }
        defer { surface?.setNeedsLayout() }
        self.destination = nil
        let y = position(list)
        if destination == .photo && y <= 0.5 {
            revealed = true
            if abs(y + extra) > 0.5 { move(to: true) }
        } else if y >= -0.5 {
            finishCollapse(in: list)
        } else {
            move(to: false)
        }
    }

    @objc private func pan(_ recognizer: UIPanGestureRecognizer) {
        handlePan(recognizer.state, velocity: recognizer.velocity(in: list?.window).y)
    }

    func handlePan(_ state: UIGestureRecognizer.State, velocity: CGFloat) {
        guard let list, hasPhoto else { return }
        if !revealed { isFlick = velocity > 720 }
        switch state {
        case .began:
            destination = nil
            panStartTime = CACurrentMediaTime()
            pull = CharacterAvatarPull(start: offset, expanded: revealed, distance: distance)
        case .changed:
            scrolled()
        case .ended, .cancelled, .failed:
            guard let gesture = pull else { return }
            pull = nil
            let y = position(list)
            switch gesture.target(at: y, velocity: velocity, revealed: revealed, cancelled: state != .ended,
                                  panDuration: CACurrentMediaTime() - panStartTime) {
            case .expand:
                // Keep native momentum, except when the pan ends before the
                // list moves. In that case there may be no deceleration or
                // idle notification to finish scrolling into the new space.
                let stationary = abs(gesture.start) <= 0.5 && abs(y) <= 0.5
                if state == .ended && velocity >= 300 && !stationary && !reduceMotion {
                    destination = .photo
                    reserveSpace(in: list)
                    scrolled()
                } else {
                    move(to: true)
                }
            case .collapse: move(to: false)
            case .scroll:
                // Wait until the portrait has scrolled past its compact position
                // before releasing the inset. Removing it too early snaps UIKit to zero.
                destination = hasInset ? .list : nil
                revealed = false
                scrolled()
            }
        default: break
        }
    }

    func move(to open: Bool) {
        guard let list else { return }
        if !revealed { isFlick = false }
        revealed = open
        destination = open ? nil : .list
        if open { reserveSpace(in: list) }
        let target = -list.adjustedContentInset.top + (open ? 0 : extra)
        list.setContentOffset(.init(x: list.contentOffset.x, y: target), animated: !reduceMotion)
        scrolled()
    }

    private func reserveSpace(in scroll: UIScrollView) {
        guard !hasInset else { return }
        extra = distance
        scroll.contentInset.top += extra
    }

    private func finishCollapse(in scroll: UIScrollView) {
        destination = nil
        revealed = false
        let reserved = extra
        extra = 0
        scroll.contentInset.top -= reserved
    }
}

struct CharacterAvatarScrollMarker: UIViewRepresentable {
    let motion: CharacterAvatarScroll
    let hasPhoto: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeUIView(context: Context) -> Marker {
        let marker = Marker()
        marker.isUserInteractionEnabled = false
        marker.motion = motion
        return marker
    }

    func updateUIView(_ uiView: Marker, context: Context) {
        motion.reduceMotion = reduceMotion
        motion.hasPhoto = hasPhoto
    }

    final class Marker: UIView {
        weak var motion: CharacterAvatarScroll?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            defer { motion?.surface?.setNeedsLayout() }
            guard window != nil else { return }
            var ancestor = superview
            while let view = ancestor {
                if let list = view as? UIScrollView {
                    motion?.attach(list, marker: self)
                    break
                }
                ancestor = view.superview
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            motion?.surface?.setNeedsLayout()
        }
    }
}
