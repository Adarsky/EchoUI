import SwiftUI

struct ChatAvatarGlass: ViewModifier {
    let isGenerating: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        let animates = isGenerating && !reduceMotion && scenePhase == .active
        let stillPhase = isGenerating ? 0.5 : 0.0
        content
            .frame(width: 44, height: 44)
            .keyframeAnimator(initialValue: 0.0, repeating: animates) { avatar, phase in
                let progress = animates ? phase : stillPhase
                avatar.glassEffect(.regular.interactive(), in: ChatAvatarGlassShape(progress: progress))
            } keyframes: { _ in
                LinearKeyframe(1, duration: 2.6)
            }
    }
}
