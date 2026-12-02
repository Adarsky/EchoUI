import SwiftUI

struct ChatAvatarFeather<Avatar: View>: View {
    let shape: ChatAvatarGlassShape
    let photoDiameter: CGFloat
    @ViewBuilder let avatar: Avatar
    @Environment(\.pixelLength) private var pixelLength

    var body: some View {
        let stops = (0...32).map { index in
            let turn = Double(index) / 32
            let expansion = shape.radialOffset(at: turn * 2 * .pi)
            let opacity = min(1, max(0, expansion / 2.4))
            return Gradient.Stop(color: .white.opacity(opacity), location: turn)
        }
        // Leave room for antialiasing on both edges when the canvas falls between pixels.
        let clearRadius = photoDiameter / 2 + 2 * pixelLength
        let scale = photoDiameter / ChatAvatarGlass.referencePhotoDiameter
        avatar
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .scaleEffect(1.08)
            .blur(radius: 2 * scale)
            .mask { AngularGradient(stops: stops, center: .center) }
            .mask {
                RadialGradient(colors: [.clear, .white], center: .center,
                               startRadius: clearRadius, endRadius: clearRadius + scale)
            }
            .clipShape(shape)
    }
}
