import CoreGraphics

struct ChatAutoScrollState {
    private(set) var isFollowing = true
    private(set) var showsScrollToBottom = false

    mutating func resumeFollowing() {
        isFollowing = true
        showsScrollToBottom = false
    }

    mutating func pauseFollowing() {
        isFollowing = false
    }

    mutating func update(
        from previous: ChatScrollMetrics,
        to current: ChatScrollMetrics,
        isUserScrolling: Bool,
        bottomThreshold: CGFloat
    ) {
        // Rebounding from an overscroll moves the viewport up while it is still at the end.
        let userMovedUp = isUserScrolling && current.visibleTop < previous.visibleTop && current.distanceToBottom > 0
        let userReturnedToBottom = isUserScrolling &&
            current.visibleTop > previous.visibleTop &&
            current.isNearBottom(within: bottomThreshold)

        if userMovedUp {
            isFollowing = false
        } else if userReturnedToBottom {
            isFollowing = true
        }

        // Separate show/hide distances avoid flickering at the bottom edge.
        let buttonThreshold = showsScrollToBottom ? bottomThreshold : max(64, bottomThreshold)
        showsScrollToBottom = !isFollowing && !current.isNearBottom(within: buttonThreshold)
    }
}
