import Foundation

/// Geometry in points. Keep the troughs above the bottom and pin the
/// waterline at the rounded ends, even for very large context windows.
struct TokenUsageWave {
    static let cornerRadius = 16.0
    let depth: Double
    let level: Double
    let energy: Double
    let amplitude: Double
    let width: Double

    init(size: CGSize, fraction: Double, scale: Double) {
        let fill = min(1, max(0, fraction))
        // Leave enough coverage for a solid baseline after subpixel antialiasing.
        let minimumDepth = max(1.6, 2 / max(1, scale))
        width = size.width
        depth = fill == 0 ? 0 : min(size.height, max(minimumDepth, size.height * fill))
        level = size.height - depth
        energy = fill * fill
        amplitude = min(size.height * fill * 0.28, level * 0.8, 1 + 9 * energy)
    }

    func surface(at x: Double, phase: Double) -> (y: Double, chop: Double, ripple: Double) {
        let angle = x * 2 * .pi / width
        let swell = sin(2 * angle - 0.78 * phase)
        let chop = sin(4 * angle + 3.2 * phase)
        let ripple = sin(7 * angle - 5.7 * phase)
        let wave = (0.8 - 0.44 * energy) * swell + (0.2 + 0.2 * energy) * chop + 0.24 * energy * ripple
        let distance = min(x, width - x)
        let t = min(1, max(0, (distance - Self.cornerRadius) / Self.cornerRadius))
        let envelope = t * t * (3 - 2 * t)
        return (level + amplitude * wave * envelope, chop * envelope, ripple * envelope)
    }

    static func speed(for fraction: Double) -> Double {
        0.22 + 0.78 * min(1, max(0, fraction))
    }

    /// Keep the current phase when the context size, speed or scene state changes.
    struct Motion {
        private var start = Date.now
        private var offset = 0.0
        private var speed = 0.0

        func phase(at date: Date) -> Double {
            offset + max(0, date.timeIntervalSince(start)) * speed
        }

        mutating func setSpeed(_ speed: Double, at date: Date) {
            offset = phase(at: date)
            start = date
            self.speed = speed
        }
    }
}
