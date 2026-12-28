import SwiftUI

struct ChatSnowfall: View {
    @AppStorage(ChatAppearanceStorageKeys.snowEnabled) private var snowEnabled = ChatAppearanceDefaults.snowEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @State private var startedAt = Date.now

    private struct Flake {
        let x = Double.random(in: 0..<1)
        let y = Double.random(in: 0..<1)
        let depth = Double.random(in: 0..<1)
        let phase = Double.random(in: 0..<(2 * .pi))

        var isCrystal: Bool { depth > 0.88 }

        func frame(in size: CGSize, at seconds: TimeInterval) -> CGRect {
            let speed = 13 + 16 * depth
            let drift = sin(seconds * (0.45 + 0.3 * depth) + phase) * 9
            let centerX = size.width * x + drift
            let centerY = (size.height * y + seconds * speed).truncatingRemainder(dividingBy: size.height)
            let diameter = isCrystal ? 10 : 1.6 + 3 * depth
            return CGRect(x: centerX - diameter / 2, y: centerY - diameter / 2, width: diameter, height: diameter)
        }
    }

    // Keep the same particles across redraws, including incoming message updates.
    private static let flakes = (0..<120).map { _ in Flake() }

    var body: some View {
        if snowEnabled {
            let color = colorScheme == .dark ? Color.white : Color(red: 0.38, green: 0.62, blue: 0.84)
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion || scenePhase != .active)) { tick in
                let seconds = reduceMotion ? 0 : max(0, tick.date.timeIntervalSince(startedAt))
                Canvas { context, size in
                    guard size.height > 0 else { return }
                    let count = max(16, Int(size.width * size.height / 4_300))
                    var crystal = context.resolve(Image(systemName: "snowflake"))
                    crystal.shading = .color(color)
                    for flake in Self.flakes.prefix(count) {
                        let rect = flake.frame(in: size, at: seconds)
                        let edgeDistance = min(rect.midY, size.height - rect.midY)
                        context.opacity = (0.23 + 0.45 * flake.depth) * min(1, edgeDistance / 18)
                        if flake.isCrystal {
                            context.draw(crystal, in: rect)
                        } else {
                            context.fill(Path(ellipseIn: rect), with: .color(color))
                        }
                    }
                }
            }
            .modifier(ChatReadingMask())
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
