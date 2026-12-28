import SwiftUI

/// A fixed layout slot keeps the reply and the scroll anchor still while the dots move.
struct TypingIndicator: View {
    var compact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let moving = !reduceMotion && scenePhase == .active
        let diameter: CGFloat = compact ? 6 : 8
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moving)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            let gap: CGFloat = compact ? 3.5 : 4
            Canvas { canvas, size in
                for index in 0..<3 {
                    let phase = (time - Double(index) * 0.16) * 2 * .pi / 1.24
                    let pulse = moving ? (cos(phase) + 1) / 2 : 0.7
                    let radius = diameter * (0.78 + 0.22 * pulse) / 2
                    let centerX = diameter / 2 + CGFloat(index) * (diameter + gap)
                    let centerY = size.height / 2 + (moving ? (0.5 - pulse) * 2.8 : 0)
                    let bounds = CGRect(x: centerX - radius, y: centerY - radius, width: radius * 2, height: radius * 2)
                    canvas.fill(Path(ellipseIn: bounds), with: .color(.secondary.opacity(0.48 + 0.52 * pulse)))
                }
            }
            .frame(width: 3 * diameter + 2 * gap, height: diameter + 5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Generating response")
        .accessibilityIdentifier(compact ? "chat.list.typing" : "chat.typing")
    }
}

#Preview("Typing") {
    TypingIndicator()
        .padding()
}
