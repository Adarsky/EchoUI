import SwiftUI

struct ChatArchivePullGesture: ViewModifier {
    let isEnabled: Bool
    let isRevealed: Bool
    let onReveal: () -> Void
    let onHide: () -> Void

    @State private var pull = ChatArchivePullState()

    func body(content: Content) -> some View {
        content
            .scrollBounceBehavior(.always, axes: .vertical)
            .onScrollPhaseChange { previous, phase, context in
                guard isEnabled else {
                    pull.cancel()
                    return
                }

                let offset = context.geometry.contentOffset.y + context.geometry.contentInsets.top
                if phase == .tracking || (phase == .interacting && previous != .tracking) {
                    pull.begin(at: offset)
                } else if previous == .interacting {
                    switch pull.end(at: offset, isRevealed: isRevealed) {
                    case .reveal: onReveal()
                    case .hide: onHide()
                    case nil: break
                    }
                } else if phase == .idle {
                    pull.cancel()
                }
            }
    }
}
