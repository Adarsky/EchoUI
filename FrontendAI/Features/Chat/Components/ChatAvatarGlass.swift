import SwiftUI

struct ChatAvatarGlass: ViewModifier {
    static let photoDiameter: CGFloat = 34

    let isGenerating: Bool
    let hasPhoto: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        let animates = !reduceMotion && scenePhase == .active
        content
            .frame(width: 44, height: 44)
            .background {
                ZStack {
                    if isGenerating {
                        Color.clear
                            .keyframeAnimator(initialValue: 0.0, repeating: animates) { base, phase in
                                let shape = ChatAvatarGlassShape(progress: animates ? phase : 0.5)
                                base.glassEffect(.regular.interactive(), in: shape)
                                    .overlay {
                                        if hasPhoto && animates {
                                            ChatAvatarFeather(shape: shape) { content }
                                        }
                                    }
                            } keyframes: { _ in
                                LinearKeyframe(1, duration: 2.6)
                            }
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.64).combined(with: .opacity))
                    }
                }
                .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.28), value: isGenerating)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }
}
