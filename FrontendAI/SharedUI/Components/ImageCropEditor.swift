import SwiftUI

struct ImageCropEditor<Adjustments: View>: View {
    @Binding var crop: ImageCrop
    var blurRadius: CGFloat = 0
    var tintOpacity: Double = 0
    var onReset: () -> Void = {}
    @ViewBuilder var adjustments: Adjustments

    @Environment(\.colorScheme) private var colorScheme
    @GestureState private var gestureCrop: ImageCrop? = nil
    private var isAvatar: Bool { crop.target == .avatar }
    private let frameShape = RoundedRectangle(cornerRadius: 24, style: .continuous)

    var body: some View {
        GeometryReader { proxy in
            let size = crop.target.previewSize(in: proxy.size)
            VStack(spacing: isAvatar ? 24 : 18) {
                Spacer(minLength: isAvatar ? 12 : 8)
                VStack(spacing: isAvatar ? 12 : 10) {
                    canvas(size: size)
                    Text("Drag to reposition and pinch to zoom")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                adjustments
                controls
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 20)
        .background(Color(.systemBackground).ignoresSafeArea())
    }

    private func canvas(size: CGSize) -> some View {
        let preview = gestureCrop ?? crop
        let scale = size.width / crop.target.outputSize.width
        let drawSize = preview.drawSize
        let background = colorScheme == .light ? Color(.secondarySystemGroupedBackground) : Color.white.opacity(0.06)
        let border = colorScheme == .light ? Color.primary.opacity(0.16) : Color.white.opacity(0.32)

        return frameShape.fill(background)
            .frame(width: size.width, height: size.height)
            .overlay {
                Image(uiImage: preview.image)
                    .resizable()
                    .frame(width: drawSize.width * scale, height: drawSize.height * scale)
                    .scaleEffect(x: preview.isMirrored ? -1 : 1, y: 1)
                    .rotationEffect(.degrees(Double(preview.quarterTurns) * 90))
                    .offset(x: preview.offset.width * scale, y: preview.offset.height * scale)
                    .blur(radius: blurRadius)
            }
            .overlay {
                Color.black.opacity(tintOpacity)
                guides(size: size)
            }
            .clipShape(frameShape)
            .overlay { frameShape.stroke(border, lineWidth: 1) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(isAvatar ? "Avatar preview" : "Wallpaper preview")
            .accessibilityIdentifier(isAvatar ? "avatarEditor.canvas" : "wallpaperEditor.canvas")
            .contentShape(.rect)
            .gesture(transformGesture(scale: scale))
    }

    private func transformGesture(scale: CGFloat) -> some Gesture {
        func adjusted(_ value: SimultaneousGesture<DragGesture, MagnifyGesture>.Value) -> ImageCrop {
            let delta = value.first?.translation ?? .zero
            return crop.adjusted(
                translation: CGSize(width: delta.width / scale, height: delta.height / scale),
                magnification: value.second?.magnification ?? 1
            )
        }

        return DragGesture().simultaneously(with: MagnifyGesture())
            .updating($gestureCrop) { value, state, _ in state = adjusted(value) }
            .onEnded { value in crop = adjusted(value) }
    }

    @ViewBuilder
    private func guides(size: CGSize) -> some View {
        if isAvatar {
            Path { path in
                let rect = CGRect(origin: .zero, size: size)
                path.addRect(rect)
                path.addEllipse(in: rect.insetBy(dx: 2, dy: 2))
            }
            .fill(Color.black.opacity(0.3), style: FillStyle(eoFill: true))
        }
        Path { path in
            for index in 1...2 {
                let x = size.width * CGFloat(index) / 3
                let y = size.height * CGFloat(index) / 3
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: size.height))
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: size.width, y: y))
            }
        }
        .stroke(Color.white.opacity(isAvatar ? 0.24 : 0.25), lineWidth: 0.9)
        if isAvatar {
            Circle().inset(by: 2).stroke(Color.white.opacity(0.5), lineWidth: 1.4)
        } else {
            frameShape.stroke(Color.white.opacity(0.5), lineWidth: 1.2)
        }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            control("Rotate Left", icon: "rotate.left") { crop.rotateLeft() }
            control("Mirror", icon: "arrow.left.and.right.righttriangle.left.righttriangle.right") { crop.mirror() }
            control("Reset", icon: "arrow.counterclockwise") {
                crop = ImageCrop(image: crop.image, target: crop.target)
                onReset()
            }
        }
    }

    private func control(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity)
                .background(colorScheme == .light ? Color(.secondarySystemFill) : Color.white.opacity(0.1))
                .clipShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}
