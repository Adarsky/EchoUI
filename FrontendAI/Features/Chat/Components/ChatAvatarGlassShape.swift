import SwiftUI

struct ChatAvatarGlassShape: Shape {
    let progress: Double

    func path(in rect: CGRect) -> Path {
        // The inset leaves room for the glass to bulge beyond its resting circle.
        let circle = rect.insetBy(dx: 3, dy: 3)
        let phase = progress * 2 * .pi
        let swell = (1 - cos(phase)) / 2
        guard swell > 0 else { return Path(ellipseIn: circle) }

        let radius = min(circle.width, circle.height) / 2
        let count = 20
        // The control polygon circumscribes the curve, so its midpoints sit at the intended radius.
        let controlScale = 1 / cos(.pi / Double(count))
        let points = (0..<count).map { index in
            let angle = Double(index) * 2 * .pi / Double(count)
            let wave = 1.65 * sin(2 * angle - phase) + 0.85 * cos(3 * angle + phase)
            let distance = (radius + swell * (0.45 + wave)) * controlScale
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
