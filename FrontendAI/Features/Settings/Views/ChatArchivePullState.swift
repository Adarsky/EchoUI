import Foundation

struct ChatArchivePullState {
    enum Action: Equatable {
        case reveal
        case hide
    }

    private enum Gesture {
        case pulling(origin: CGFloat)
        case hiding(threshold: CGFloat)
    }

    private static let topTolerance: CGFloat = 12
    private static let revealDistance: CGFloat = 48
    private static let cancelDistance: CGFloat = 36
    private static let hideDistance: CGFloat = 22
    private static let minimumUpwardMovement: CGFloat = 6

    private var gesture: Gesture?
    private(set) var distance: CGFloat = 0
    private(set) var isReady = false

    var isTracking: Bool { gesture != nil }
    var progress: CGFloat { isReady ? 1 : distance / Self.revealDistance }

    mutating func begin(at offset: CGFloat, isRevealed: Bool) {
        cancel()
        if isRevealed {
            gesture = .hiding(threshold: max(Self.hideDistance, offset + Self.minimumUpwardMovement))
        } else if offset <= Self.topTolerance {
            // A new pull must not inherit the previous bounce.
            gesture = .pulling(origin: min(0, offset))
        }
    }

    mutating func update(at offset: CGFloat) -> Action? {
        switch gesture {
        case .pulling(let origin):
            distance = max(0, origin - offset)
            // Allow a little movement back while the finger lifts.
            isReady = distance >= (isReady ? Self.cancelDistance : Self.revealDistance)
        case .hiding(let threshold) where offset >= threshold:
            cancel()
            return .hide
        default:
            break
        }
        return nil
    }

    mutating func end(at offset: CGFloat, willDecelerate: Bool) -> Action? {
        if let action = update(at: offset) { return action }
        // Only a swipe that started with a visible archive can hide it on inertia.
        if case .hiding = gesture, willDecelerate { return nil }
        defer { cancel() }
        return isReady ? .reveal : nil
    }

    mutating func cancel() {
        self = ChatArchivePullState()
    }
}
