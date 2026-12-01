import SwiftUI

struct ChatHeaderName: View {
    let name: String
    let isGenerating: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if isGenerating && !reduceMotion && scenePhase == .active {
                let gray = Color(white: colorScheme == .light ? 0.32 : 0.64)
                let shadow = Color.black.opacity(colorScheme == .light ? 0.75 : 0.35)
                KeyframeAnimator(initialValue: -0.3, repeating: true) { center in
                    Text(name)
                        .foregroundStyle(LinearGradient(
                            colors: [gray, .white, gray],
                            startPoint: UnitPoint(x: center - 0.3, y: 0.5),
                            endPoint: UnitPoint(x: center + 0.3, y: 0.5)
                        ))
                        .shadow(color: shadow, radius: 0.9)
                } keyframes: { _ in
                    LinearKeyframe(1.3, duration: 2.2)
                }
            } else {
                Text(name).foregroundStyle(.primary)
            }
        }
        .font(.headline)
        .lineLimit(1)
    }
}
