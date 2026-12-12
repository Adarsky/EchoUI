import SwiftUI

struct ChatMessageSelectionJiggle: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 0.0, repeating: isActive) { content, phase in
            content.visualEffect { effect, geometry in
                // Limit travel at the corners, including for very tall Markdown messages.
                let extent = max(1, max(geometry.size.width, geometry.size.height))
                let angle = isActive ? phase * min(0.025, 6 / extent) : 0
                return effect.rotationEffect(.radians(angle))
                    .offset(x: isActive ? phase * 0.7 : 0)
            }
        } keyframes: { _ in
            CubicKeyframe(1.0, duration: 0.055)
            CubicKeyframe(-1.0, duration: 0.11)
            CubicKeyframe(0.0, duration: 0.055)
        }
    }
}
