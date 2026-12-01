import SwiftUI

struct ChatAvatarFeather: ViewModifier {
    let shape: ChatAvatarGlassShape
    @Environment(\.pixelLength) private var pixelLength

    func body(content: Content) -> some View {
        let stops = (0...32).map { index in
            let turn = Double(index) / 32
            let expansion = shape.radialOffset(at: turn * 2 * .pi)
            let opacity = min(1, max(0, expansion / 2.4))
            return Gradient.Stop(color: .white.opacity(opacity), location: turn)
        }
        // Keep even the antialiased edge of the photo clear of the feather.
        let clearRadius = ChatAvatarGlass.photoDiameter / 2 + pixelLength
        content.background {
            content
                .scaleEffect(1.08)
                .blur(radius: 2)
                .mask { AngularGradient(stops: stops, center: .center) }
                .mask {
                    RadialGradient(colors: [.clear, .white], center: .center,
                                   startRadius: clearRadius, endRadius: clearRadius + 1)
                }
                .clipShape(shape)
        }
    }
}
