import SwiftUI

struct ChatHeaderName: View {
    let name: String
    let isGenerating: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if isGenerating && !reduceMotion && scenePhase == .active {
                KeyframeAnimator(initialValue: -0.5, repeating: true) { center in
                    Text(name)
                        .foregroundStyle(LinearGradient(
                            colors: [.primary, .primary.opacity(0.97), .primary],
                            startPoint: UnitPoint(x: center - 0.5, y: 0.5),
                            endPoint: UnitPoint(x: center + 0.5, y: 0.5)
                        ))
                } keyframes: { _ in
                    LinearKeyframe(1.5, duration: 4)
                }
            } else {
                Text(name).foregroundStyle(.primary)
            }
        }
        .font(.headline)
        .lineLimit(1)
    }
}
