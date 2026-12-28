import SwiftUI

@Animatable
struct TokenUsageLiquid: View {
    var fraction: Double

    @AnimatableIgnored @Environment(\.colorScheme) private var colorScheme
    @AnimatableIgnored @Environment(\.scenePhase) private var scenePhase
    @AnimatableIgnored @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AnimatableIgnored @Environment(\.displayScale) private var displayScale
    @AnimatableIgnored @State private var motion = TokenUsageWave.Motion()

    // A fixed Bayer grid keeps the texture still as waves travel through it.
    private static let bayer = [
         0,  8,  2, 10,
        12,  4, 14,  6,
         3, 11,  1,  9,
        15,  7, 13,  5
    ]

    var body: some View {
        let paused = reduceMotion || scenePhase != .active || fraction <= 0
        let speed = paused ? 0 : TokenUsageWave.speed(for: fraction)
        let color = waterColor
        let dark = colorScheme == .dark
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: paused)) { tick in
            let phase = motion.phase(at: tick.date)
            Canvas { context, size in
                guard fraction > 0, size.width > 0, size.height > 0 else { return }
                let wave = TokenUsageWave(size: size, fraction: fraction, scale: displayScale)
                let (water, pixels) = paths(in: size, wave: wave, phase: phase)
                context.fill(water, with: .linearGradient(
                    Gradient(colors: [color.opacity(dark ? 0.19 : 0.24), color.opacity(dark ? 0.31 : 0.41)]),
                    startPoint: CGPoint(x: 0, y: wave.level),
                    endPoint: CGPoint(x: 0, y: size.height)
                ))
                let contrast = (dark ? 0.26 : 0.38) * min(1, wave.depth / 3)
                context.fill(pixels, with: .color(color.opacity(contrast)), style: FillStyle(antialiased: false))
            }
        }
        .onChange(of: speed, initial: true) { _, value in
            motion.setSpeed(value, at: .now)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var waterColor: Color {
        let green = Color(red: 0.20, green: 0.72, blue: 0.32)
        let yellow = Color(red: 0.95, green: 0.72, blue: 0.16)
        let orange = Color(red: 0.94, green: 0.38, blue: 0.12)
        let crimson = Color(red: 0.86, green: 0.08, blue: 0.24)
        switch fraction {
        case ...0.1: return green
        case ...0.5: return green.mix(with: yellow, by: (fraction - 0.1) / 0.4)
        case ...0.85: return yellow.mix(with: orange, by: (fraction - 0.5) / 0.35)
        default: return orange.mix(with: crimson, by: (fraction - 0.85) / 0.15)
        }
    }

    private func paths(in size: CGSize, wave: TokenUsageWave, phase: Double) -> (water: Path, pixels: Path) {
        let pixel = max(2, ceil(size.width / 240))
        let columns = Int(ceil(size.width / pixel))
        let rows = Int(ceil(size.height / pixel))
        var water = Path()
        var pixels = Path()
        water.move(to: CGPoint(x: 0, y: size.height))

        for column in 0..<columns {
            let x = Double(column) * pixel
            let (surface, chop, ripple) = wave.surface(at: x + pixel / 2, phase: phase)
            // Antialias one continuous silhouette. Only the dither cells snap to the grid.
            water.addLine(to: CGPoint(x: x, y: surface))
            water.addLine(to: CGPoint(x: x + pixel, y: surface))

            // A second moving band stays visible below the surface even at 100% fill.
            let band = surface + min(wave.depth, 6 + 8 * wave.energy) * (0.9 + 0.43 * chop + 0.25 * wave.energy * ripple)
            let firstRow = max(0, Int(surface / pixel))
            for row in firstRow..<rows {
                let y = Double(row) * pixel
                let crest = max(0, 1 - max(0, y - surface) / (3 * pixel))
                let glint = max(0, 1 - abs(y - band) / (4 * pixel))
                let density = 0.08 + max(0.82 * crest, 0.51 * glint)
                let threshold = Self.bayer[(row % 4) * 4 + column % 4]
                if Double(threshold) + 0.5 < 16 * density {
                    let top = max(surface, y)
                    pixels.addRect(CGRect(x: x, y: top, width: pixel, height: y + pixel - top))
                }
            }
        }
        water.addLine(to: CGPoint(x: Double(columns) * pixel, y: size.height))
        water.closeSubpath()
        return (water, pixels)
    }
}
