import SwiftUI

struct ChatAvatarGlass: ViewModifier {
    static let photoDiameter: CGFloat = 42
    // The original wave was drawn on a 44 pt canvas around a 34 pt avatar.
    static let referencePhotoDiameter: CGFloat = 34

    static func canvasDiameter(for avatarDiameter: CGFloat) -> CGFloat {
        avatarDiameter / referencePhotoDiameter * ChatAvatarGlassShape.referenceSide
    }

    let isGenerating: Bool
    let hasPhoto: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .background {
                ZStack {
                    if isGenerating {
                        GeometryReader { geometry in
                            let size = geometry.size
                            glass(around: content, diameter: min(size.width, size.height))
                                .position(x: size.width / 2, y: size.height / 2)
                        }
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.64).combined(with: .opacity))
                    }
                }
                .animation(.easeInOut(duration: reduceMotion ? 0.15 : 0.28), value: isGenerating)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }

    private func glass(around avatar: Content, diameter: CGFloat) -> some View {
        let animates = !reduceMotion && scenePhase == .active
        let side = Self.canvasDiameter(for: diameter)
        return avatar
            .keyframeAnimator(initialValue: 0.0, repeating: animates) { photo, phase in
                let shape = ChatAvatarGlassShape(progress: animates ? phase : 0.5)
                Color.clear.glassEffect(.regular.interactive(), in: shape)
                    .overlay {
                        if hasPhoto && animates {
                            ChatAvatarFeather(shape: shape, photoDiameter: diameter) { photo }
                        }
                    }
            } keyframes: { _ in
                LinearKeyframe(1, duration: 2.6)
            }
            .frame(width: side, height: side)
    }
}
