import CoreGraphics
import Foundation

/// Only the shape is timed. The vertical position follows the list even when the
/// finger reverses direction halfway through the transition.
struct AvatarTransition {
    struct Pose: Equatable {
        var progress: CGFloat
        var roundness: CGFloat

        static let circle = Pose(progress: 0, roundness: 1)
        static let photo = Pose(progress: 1, roundness: 0)
    }

    private(set) var pose: Pose = .circle
    private var target: Pose = .circle
    private(set) var outgoingOpacity: CGFloat = 0
    private var startOpacity: CGFloat = 0
    private var start: Pose = .circle
    private var elapsed: TimeInterval = 0
    private var duration: TimeInterval = 0
    var isMoving: Bool { pose != target || outgoingOpacity > 0 }

    mutating func setExpanded(_ expanded: Bool, fast: Bool, animated: Bool) {
        let next: Pose = expanded ? .photo : .circle
        guard animated else {
            pose = next
            target = next
            outgoingOpacity = 0
            return
        }
        guard next != target else { return }
        start = pose
        target = next
        // A reversal must not bring a dismissed carousel page back into view.
        if !expanded && start.progress > 0 && outgoingOpacity == 0 { outgoingOpacity = 1 }
        startOpacity = outgoingOpacity
        elapsed = 0
        let travel = abs(next.progress - start.progress)
        duration = (expanded ? (fast ? 0.20 : 0.24) : 0.23) * max(0.35, sqrt(travel))
    }

    mutating func advance(by delta: TimeInterval) {
        guard isMoving else { return }
        elapsed += max(0, delta)
        // Avoid keeping the display link alive for a rounding residual.
        guard duration - elapsed > 0.000001 else {
            pose = target
            outgoingOpacity = 0
            return
        }
        let t = CGFloat(elapsed / duration)
        // Give the first frame a small lead without throwing away the middle
        // of a short flick. Come to rest with zero velocity.
        let eased = t * t * (3 - 2 * t) + 0.55 * t * (1 - t) * (1 - t)
        outgoingOpacity = startOpacity * (1 - eased)
        pose.progress = start.progress + (target.progress - start.progress) * eased
        if target == .photo {
            pose.roundness = start.roundness * (1 - eased) * (1 - eased)
        } else {
            let close = min(1, t / 0.42)
            pose.roundness = start.roundness + (1 - start.roundness) * close * close * (3 - 2 * close)
        }
    }
}

struct AvatarLayout {
    let image: CGRect
    let cornerRadius: CGFloat
    let camera: CGPoint
    let cameraOpacity: CGFloat
    let opacity: CGFloat
    let captionOpacity: CGFloat

    init(row: CGRect, width: CGFloat, inset: CGFloat, offset: CGFloat, pose: AvatarTransition.Pose,
         reduceMotion: Bool, direction: CGFloat) {
        let progress = pose.progress
        // The list can settle a fraction of a point off the top at 3x scale.
        let shrink = reduceMotion || offset <= 0.5 ? 0 : min(1, offset / 94)
        let size = 114 - shrink * 42
        let circleTop = row.minY + 8 + shrink * 21
        let photoWidth = size + (width - size) * progress

        // Once the list moves up past the compact position, carry the still
        // closing photo up with it. Do not squash it against the status bar.
        let travel = max(0, offset)
        let height = max(1, row.maxY + inset + travel)
        let stretch = max(0, height - width) * progress * (1 - progress)
        let photoHeight = size + (height - size) * progress - stretch
        let top = circleTop - (circleTop + inset + travel) * progress - stretch
        image = CGRect(x: (width - photoWidth) / 2, y: top, width: photoWidth, height: photoHeight)
        cornerRadius = min(photoWidth, photoHeight) * pose.roundness / 2
        let across = 1 - (1 - progress) * (1 - progress)
        let down = progress * progress * progress
        let x = size * 0.36 + (width / 2 - 43 - size * 0.36) * across
        let y = circleTop + size * 0.86
        camera = CGPoint(x: width / 2 + x * direction, y: y + (row.maxY - 46 - y) * down)
        // The camera leaves before crossing the navigation controls. The
        // image itself must keep moving for the rest of the collapse.
        cameraOpacity = 1 - min(1, max(0, offset - 36) / 72)
        opacity = 1 - min(1, max(0, offset - 44) / 86) * (1 - progress)
        captionOpacity = min(1, max(0, (row.maxY - 60) / 96))
    }
}
