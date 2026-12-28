import SwiftUI

extension MomentDesign {
    var colors: (Color, Color, Color) {
        switch palette {
        case .harbor: (.moment(0x293464), .moment(0xE98B7B), .moment(0xFFCD91))
        case .sunset: (.moment(0x392863), .moment(0xBE4257), .moment(0xFFBD78))
        case .lagoon: (.moment(0x063954), .moment(0x006B71), .moment(0x79FFD2))
        case .aurora: (.moment(0x1C285C), .moment(0x6243B3), .moment(0xC4ABFF))
        case .custom: (.moment(top), .moment(bottom), .moment(highlight))
        }
    }

    var quoteFont: Font {
        if let customFontName, UIFont(name: customFontName, size: 20) != nil {
            return .custom(customFontName, size: 20, relativeTo: .title3)
        }
        let font: Font.Design = switch typeface {
        case .standard: .default
        case .serif: .serif
        case .mono: .monospaced
        case .rounded: .rounded
        }
        return .system(.title3, design: font, weight: .medium)
    }
}

extension Color {
    static func moment(_ rgb: UInt32) -> Self {
        Color(.sRGB, red: Double((rgb >> 16) & 255) / 255,
              green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }
}

/// A periodic alpha mask. Each pixel chooses between adjacent levels using a
/// Bayer threshold. Moving the cached tile costs two draws, not a CPU render per frame.
enum MomentDither {
    private static let bayer = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
    static let wave = texture(frequency: 1.15, slope: 0.28)
    static let swell = texture(frequency: 0.76, slope: -0.34)

    static func texture(frequency: Double, slope: Double) -> CGImage {
        let width = 512, height = 256
        var pixels = [UInt8](repeating: 0, count: width * height)
        let tau = 2 * Double.pi
        for x in 0..<width {
            let u = Double(x) / Double(width)
            let phase = slope * u + 0.14 * sin(u * tau * frequency) + 0.035 * sin(u * tau * 2.6)
            for y in 0..<height {
                let t = Double(y) / Double(height) + phase
                let envelope = pow(0.5 + 0.5 * cos(t * tau), 3)
                let value = envelope * 3
                let threshold = (Double(bayer[(y % 4) * 4 + x % 4]) + 0.5) / 16
                pixels[y * width + x] = UInt8(floor(value + threshold) * 85)
            }
        }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: CGDataProvider(data: Data(pixels) as CFData)!, decode: nil,
                       shouldInterpolate: false, intent: .defaultIntent)!
    }
}

struct MomentBackdrop: View {
    let design: MomentDesign
    var cover: Data?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var powerSaving = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var visible = true

    var body: some View {
        let (top, bottom, highlight) = design.colors
        let paused = !design.motion || reduceMotion || scenePhase != .active || powerSaving || !visible
        let strength = max(0, min(1, design.strength))
        let customImage = design.photo ?? (design.useStoryCover ? cover : nil)
        let harbor = customImage == nil && design.palette == .harbor
        ZStack {
            LinearGradient(colors: [top, bottom], startPoint: .topLeading, endPoint: .bottomTrailing)
            if harbor {
                Color.clear.overlay(alignment: .trailing) {
                    Image(.momentHarbor).resizable().scaledToFill()
                }.clipped()
            } else if let customImage, let image = UIImage(data: customImage) {
                Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }
                    .clipped()
                    .overlay(Color.black.opacity(0.14))
            }
            if strength > 0 {
                highlight.mask {
                    TimelineView(.animation(minimumInterval: 1 / 24, paused: paused)) { tick in
                        let cycle = max(4, min(design.duration, 24))
                        let time = paused ? 0.34 : tick.date.timeIntervalSinceReferenceDate / cycle
                        Canvas { context, size in
                            context.blendMode = .screen
                            draw(MomentDither.wave, in: &context, size: size, phase: time, opacity: strength * 0.82)
                            draw(MomentDither.swell, in: &context, size: size, phase: time * 0.57 + 0.24, opacity: strength * 0.56)
                        }
                        .luminanceToAlpha()
                    }
                }
                .blendMode(.screen)
                .opacity(harbor ? 0.6 : 1)
            }
            if harbor {
                LinearGradient(colors: [.moment(0x121631).opacity(0.94), .moment(0x1A1B3C).opacity(0.70), .clear],
                               startPoint: .leading, endPoint: .trailing)
            } else {
                LinearGradient(colors: [.black.opacity(0.53), .black.opacity(0.13)],
                               startPoint: .leading, endPoint: .trailing)
            }
            LinearGradient(colors: [.black.opacity(0.14), .clear, .black.opacity(0.48)],
                           startPoint: .top, endPoint: .bottom)
        }
        .compositingGroup()
        .clipped()
        .accessibilityHidden(true)
        .onScrollVisibilityChange(threshold: 0.01) { visible = $0 }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            powerSaving = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    private func draw(_ texture: CGImage, in context: inout GraphicsContext,
                      size: CGSize, phase: Double, opacity: Double) {
        context.opacity = opacity
        let image = Image(decorative: texture, scale: 1).interpolation(.none)
        let offset = (phase - floor(phase)) * size.height
        for y in [offset - size.height, offset] {
            context.draw(image, in: CGRect(x: 0, y: y, width: size.width, height: size.height))
        }
    }
}
