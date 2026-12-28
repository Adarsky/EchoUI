import SwiftUI
import UIKit

extension EnvironmentValues {
    @Entry var chatReadingAreas: ChatReadingAreas? = nil
}

/// The keyboard and each context menu have separate hosting controllers.
/// Keep only weak view references so the background can locate the visible
/// text across those boundaries without retaining messages or their contents.
@MainActor
final class ChatReadingAreas {
    fileprivate let markers = NSHashTable<ChatReadingMarkerView>.weakObjects()

    func frames(in viewport: UIView) -> [CGRect] {
        guard let window = viewport.window else { return [] }
        let visible = viewport.bounds.insetBy(dx: -20, dy: -20)
        var frames: [CGRect] = []
        for marker in markers.allObjects where marker.window === window {
            let local = viewport.convert(visible, to: marker)
            guard marker.bounds.intersects(local) else { continue }
            for frame in marker.lines where frame.intersects(local) {
                frames.append(marker.convert(frame, to: viewport))
            }
        }
        return frames
    }
}

/// Native Text reports its exact lines. TextKit, math and document views
/// supply a block boundary when SwiftUI has no line layout for them.
private struct EmbeddedReadingBounds: PreferenceKey {
    static var defaultValue: [Anchor<CGRect>] { [] }

    static func reduce(value: inout [Anchor<CGRect>], nextValue: () -> [Anchor<CGRect>]) {
        value.append(contentsOf: nextValue())
    }
}

extension View {
    func chatEmbeddedText() -> some View {
        anchorPreference(key: EmbeddedReadingBounds.self, value: .bounds) { [$0] }
    }
}

struct ChatReadingText: ViewModifier {
    let enabled: Bool
    @Environment(\.chatReadingAreas) private var areas

    func body(content: Content) -> some View {
        if enabled, let areas {
            content
                .backgroundPreferenceValue(Text.LayoutKey.self) { layouts in
                    if !layouts.isEmpty {
                        GeometryReader { proxy in
                            let lines = layouts.flatMap { item in
                                let origin = proxy[item.origin]
                                return item.layout.map {
                                    $0.typographicBounds.rect.offsetBy(dx: origin.x, dy: origin.y)
                                }
                            }
                            ChatReadingMarker(areas: areas, lines: lines)
                        }
                    }
                }
                .backgroundPreferenceValue(EmbeddedReadingBounds.self) { bounds in
                    if !bounds.isEmpty {
                        GeometryReader { proxy in
                            ChatReadingMarker(areas: areas, lines: bounds.map { proxy[$0] })
                        }
                    }
                }
        } else {
            content
        }
    }
}

private final class ChatReadingMarkerView: UIView {
    var lines: [CGRect] = []
}

private struct ChatReadingMarker: UIViewRepresentable {
    let areas: ChatReadingAreas
    let lines: [CGRect]

    func makeUIView(context: Context) -> ChatReadingMarkerView {
        let marker = ChatReadingMarkerView()
        marker.isUserInteractionEnabled = false
        areas.markers.add(marker)
        return marker
    }

    func updateUIView(_ uiView: ChatReadingMarkerView, context: Context) {
        uiView.lines = lines
    }
}

private struct ChatReadingViewport: UIViewRepresentable {
    let areas: ChatReadingAreas
    @Binding var frames: [CGRect]

    final class Coordinator {
        var link: UIUpdateLink?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIView {
        let viewport = UIView()
        viewport.isUserInteractionEnabled = false
        // A passive link follows scrolling, the keyboard and streaming layout.
        // It never requests another display frame while the screen is at rest.
        let link = UIUpdateLink(view: viewport) { [weak viewport] _, _ in
            guard let viewport else { return }
            let current = areas.frames(in: viewport)
            if frames != current { frames = current }
        }
        context.coordinator.link = link
        link.isEnabled = true
        return viewport
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.link?.isEnabled = false
        coordinator.link = nil
    }
}

/// A soft cutout in the moving layer only. The wallpaper remains continuous.
struct ChatReadingMask: ViewModifier {
    @Environment(\.chatReadingAreas) private var areas
    @State private var frames: [CGRect] = []

    func body(content: Content) -> some View {
        if let areas {
            content
                .mask {
                    Canvas { context, size in
                        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
                        guard !frames.isEmpty else { return }
                        context.blendMode = .destinationOut
                        var core = Path()
                        var halo = Path()
                        for frame in frames {
                            core.addRect(frame)
                            halo.addRoundedRect(in: frame.insetBy(dx: -9, dy: -7),
                                                cornerSize: CGSize(width: 8, height: 8))
                        }
                        context.fill(core, with: .color(.white))
                        context.drawLayer { edge in
                            edge.addFilter(.blur(radius: 4))
                            edge.fill(halo, with: .color(.white))
                        }
                    }
                }
                .background { ChatReadingViewport(areas: areas, frames: $frames) }
        } else {
            content
        }
    }
}
