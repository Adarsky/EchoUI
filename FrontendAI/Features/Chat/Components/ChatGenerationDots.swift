import SwiftUI

/// The animation owns its clock. A new response can reverse an unfinished fade
/// without resetting the wave or leaving the previous response's timer behind.
struct GenerationDotEnvelope {
    static let rise = 0.46
    static let dissolve = 0.82
    let origin: TimeInterval
    private var changed: TimeInterval
    private var from: CGFloat = 0
    private var running = true

    init(at time: TimeInterval) {
        origin = time
        changed = time
    }

    mutating func setRunning(_ value: Bool, at time: TimeInterval) {
        guard value != running else { return }
        from = strength(at: time)
        changed = time
        running = value
    }

    func strength(at time: TimeInterval) -> CGFloat {
        let duration = running ? Self.rise : Self.dissolve
        let t = min(1, max(0, (time - changed) / duration))
        let eased = t * t * (3 - 2 * t)
        return from + ((running ? 1 : 0) - from) * eased
    }
}

/// A fixed screen-space halftone. Only the two wave centers and the radii move.
struct GenerationDotField {
    private static let bayer = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
    let pitch: CGFloat
    let columns, rows: Int
    private let origin, a, b: CGPoint
    private let inverseWidth, inverseHeight, intensity: CGFloat

    init(size: CGSize, seconds: TimeInterval, strength: CGFloat) {
        // Keep roughly fifty columns on a phone and bound the work on iPad.
        pitch = max(8, sqrt(size.width * size.height / 11_000).rounded(.up))
        columns = Int(size.width / pitch)
        rows = Int(size.height / pitch)
        origin = CGPoint(x: (size.width - CGFloat(columns - 1) * pitch) / 2,
                         y: (size.height - CGFloat(rows - 1) * pitch) / 2)

        let phase = (seconds - 1.4) * .pi / 4.44
        let x = 0.5 - 0.28 * sin(phase + 0.12)
        let y = 0.5 - 0.127 * cos(phase * 0.94 + 0.21)
        let dx = 0.157 * cos(phase * 1.33 - 0.3)
        let dy = 0.31 * sin(phase * 0.92 - 0.34)
        a = CGPoint(x: size.width * (x + dx), y: size.height * (y + dy))
        b = CGPoint(x: size.width * (x - dx), y: size.height * (y - dy))
        inverseWidth = 1 / max(1, size.width * 0.56)
        inverseHeight = 1 / max(1, size.height * 0.39)
        intensity = min(1, max(0, strength)) * (0.78 + 0.22 * cos(2 * phase))
    }

    private func weight(at point: CGPoint, center: CGPoint) -> CGFloat {
        let x = (point.x - center.x) * inverseWidth
        let y = (point.y - center.y) * inverseHeight
        let value = max(0, 1 - x * x - y * y)
        return value * value
    }

    func center(column: Int, row: Int) -> CGPoint {
        CGPoint(x: origin.x + CGFloat(column) * pitch, y: origin.y + CGFloat(row) * pitch)
    }

    func radius(at point: CGPoint, column: Int, row: Int) -> CGFloat {
        let first = weight(at: point, center: a)
        let second = weight(at: point, center: b)
        let level = (first + second - first * second) * intensity * 4
        guard level > 0 else { return 0 }

        // Stagger the four size steps with a stationary ordered threshold.
        // Soften the crossing within each step to avoid temporal shimmer.
        let threshold = CGFloat(Self.bayer[(row & 3) * 4 + (column & 3)]) / 16
        let base = level.rounded(.down)
        let t = min(1, max(0, (level - base - 0.04 - 0.64 * threshold) / 0.32))
        return pitch * 0.065 * (base + t * t * (3 - 2 * t))
    }

    func path() -> Path {
        var path = Path()
        guard intensity > 0 else { return path }
        for row in 0..<rows {
            for column in 0..<columns {
                let point = center(column: column, row: row)
                let r = radius(at: point, column: column, row: row)
                guard r > 0 else { continue }
                path.addEllipse(in: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2))
            }
        }
        return path
    }
}

struct ChatGenerationDots: View {
    let wallpaper: UIImage?
    let tint: Double

    private struct PaletteSource: Equatable {
        let image: UIImage?
        let tint: Double
    }

    @Environment(\.isGenerating) private var running
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var scheme
    @State private var envelope: GenerationDotEnvelope?
    @State private var palette: UIImage?

    var body: some View {
        ZStack {
            if scenePhase == .active, let envelope {
                Group {
                    if reduceMotion {
                        dots(seconds: 1.1, strength: 0.7)
                            .opacity(running ? 1 : 0)
                            .animation(.easeOut(duration: GenerationDotEnvelope.dissolve), value: running)
                    } else {
                        TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
                            let time = CACurrentMediaTime()
                            dots(seconds: time - envelope.origin, strength: envelope.strength(at: time))
                        }
                    }
                }
                .modifier(ChatReadingMask())
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: PaletteSource(image: wallpaper, tint: tint)) {
            guard let wallpaper else { palette = nil; return }
            let map = await ChatGenerationPalette.make(from: wallpaper, tint: tint)
            guard !Task.isCancelled else { return }
            palette = map
        }
        .task(id: running) {
            let time = CACurrentMediaTime()
            if running {
                if envelope == nil { envelope = GenerationDotEnvelope(at: time) }
                else { envelope?.setRunning(true, at: time) }
            } else if envelope != nil {
                envelope?.setRunning(false, at: time)
                do { try await Task.sleep(for: .seconds(GenerationDotEnvelope.dissolve)) } catch { return }
                if !Task.isCancelled { envelope = nil }
            }
        }
        .onDisappear { envelope = nil }
    }

    private func dots(seconds: TimeInterval, strength: CGFloat) -> some View {
        let originalSize = wallpaper?.size
        let opacity = palette != nil ? 0.60 : (scheme == .dark ? 0.49 : 0.34)
        return Canvas(rendersAsynchronously: true) { [palette] context, size in
            let field = GenerationDotField(size: size, seconds: seconds, strength: strength)
            context.opacity = opacity
            context.fill(field.path(), with: .color(.primary))
            if let palette, let original = originalSize {
                // Match the wallpaper's aspect fill using the original image dimensions.
                let scale = max(size.width / original.width, size.height / original.height)
                let width = original.width * scale
                let height = original.height * scale
                context.blendMode = .sourceIn
                context.opacity = 1
                context.draw(Image(uiImage: palette), in: CGRect(
                    x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height
                ))
            }
        }
    }
}
