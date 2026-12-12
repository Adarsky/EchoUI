import Foundation

struct ChatArchivePullState {
    enum Action: Equatable {
        case reveal
        case hide
    }

    private static let topTolerance: CGFloat = 12
    private static let revealDistance: CGFloat = 48
    private static let hideDistance: CGFloat = 28

    private var startOffset: CGFloat?

    mutating func begin(at offset: CGFloat) {
        startOffset = offset
    }

    mutating func end(at offset: CGFloat, isRevealed: Bool) -> Action? {
        defer { cancel() }
        guard let startOffset else { return nil }
        if isRevealed {
            return offset >= Self.hideDistance && offset > startOffset ? .hide : nil
        }
        if startOffset <= Self.topTolerance, offset <= min(0, startOffset) - Self.revealDistance {
            return .reveal
        }
        return nil
    }

    mutating func cancel() {
        startOffset = nil
    }
}
