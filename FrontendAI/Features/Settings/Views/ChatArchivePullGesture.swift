import SwiftUI

struct ChatArchivePullGesture: ViewModifier {
    let isEnabled: Bool
    let isRevealed: Bool
    @Binding var pull: ChatArchivePullState
    let onReveal: () -> Void
    let onHide: () -> Void

    func body(content: Content) -> some View {
        content
            .scrollBounceBehavior(.always, axes: .vertical)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                let offset = (geometry.contentOffset.y + geometry.contentInsets.top).rounded()
                return isRevealed ? offset : min(0, offset)
            } action: { _, offset in
                guard isEnabled, pull.isTracking else { return }
                if pull.update(at: offset) == .hide { onHide() }
            }
            .onScrollPhaseChange { previous, phase, context in
                guard isEnabled else {
                    pull.cancel()
                    return
                }

                let offset = context.geometry.contentOffset.y + context.geometry.contentInsets.top
                if phase == .tracking || (phase == .interacting && previous != .tracking) {
                    pull.begin(at: offset, isRevealed: isRevealed)
                } else if previous == .interacting {
                    switch pull.end(at: offset, willDecelerate: phase == .decelerating) {
                    case .reveal: onReveal()
                    case .hide: onHide()
                    case nil: break
                    }
                } else if phase == .idle || phase == .animating {
                    pull.cancel()
                }
            }
            .sensoryFeedback(.impact(weight: .heavy, intensity: 0.9), trigger: pull.isReady || isRevealed) { _, ready in
                ready
            }
            .onChange(of: isEnabled) { pull.cancel() }
            .onDisappear { pull.cancel() }
    }
}
