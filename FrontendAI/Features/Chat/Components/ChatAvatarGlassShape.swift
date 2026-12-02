import SwiftUI

struct ChatAvatarGlassShape: Shape {
    static let referenceSide: CGFloat = 44
    private let phase: Double
    private let swell: Double

    init(progress: Double) {
        phase = progress * 2 * .pi
        swell = (1 - cos(phase)) / 2
    }

    func radialOffset(at angle: Double) -> Double {
        let wave = 1.65 * sin(2 * angle - phase) + 0.85 * cos(3 * angle + phase)
        return swell * (0.45 + wave)
    }

    func path(in rect: CGRect) -> Path {
        // The inset leaves room for the glass to bulge beyond its resting circle.
        let side = min(rect.width, rect.height)
        let scale = side / Self.referenceSide
        let radius = side / 2 - 3 * scale
        guard swell > 0 else {
            return Path(ellipseIn: CGRect(x: rect.midX - radius, y: rect.midY - radius,
                                          width: 2 * radius, height: 2 * radius))
        }
        let count = 20
        // The control polygon circumscribes the curve, so its midpoints sit at the intended radius.
        let controlScale = 1 / cos(.pi / Double(count))
        let points = (0..<count).map { index in
            let angle = Double(index) * 2 * .pi / Double(count)
            let distance = (radius + radialOffset(at: angle) * scale) * controlScale
            return CGPoint(x: rect.midX + distance * cos(angle),
                           y: rect.midY + distance * sin(angle))
        }

        // Joining at the midpoints gives the glass a continuous tangent all the way around.
        func midpoint(after index: Int) -> CGPoint {
            let control = points[index]
            let next = points[(index + 1) % count]
            return CGPoint(x: (control.x + next.x) / 2, y: (control.y + next.y) / 2)
        }

        var path = Path()
        path.move(to: midpoint(after: count - 1))
        for index in points.indices {
            path.addQuadCurve(to: midpoint(after: index), control: points[index])
        }
        path.closeSubpath()
        return path
    }
}
