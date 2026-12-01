import SwiftUI

struct ChatAvatarGlass: ViewModifier {
    static let photoDiameter: CGFloat = 32

    let isGenerating: Bool
    let hasPhoto: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        let animates = isGenerating && !reduceMotion && scenePhase == .active
        let stillPhase = isGenerating ? 0.5 : 0.0
        content
            .frame(width: 44, height: 44)
            .keyframeAnimator(initialValue: 0.0, repeating: animates) { avatar, phase in
                let shape = ChatAvatarGlassShape(progress: animates ? phase : stillPhase)
                Group {
                    if animates && hasPhoto {
                        avatar.modifier(ChatAvatarFeather(shape: shape))
                    } else {
                        avatar
                    }
                }
                .glassEffect(.regular.interactive(), in: shape)
            } keyframes: { _ in
                LinearKeyframe(1, duration: 2.6)
            }
    }
}
