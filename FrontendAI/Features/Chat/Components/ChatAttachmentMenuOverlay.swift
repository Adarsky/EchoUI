import SwiftUI

struct ChatAttachmentMenuOverlay: View {
    let draft: ChatAttachmentDraft
    let source: CGRect
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.layoutDirection) private var direction
    @State private var size = CGSize.zero
    @State private var expanded = false

    private var compact: Bool { verticalSizeClass == .compact }
    private var motion: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.32, dampingFraction: 0.82)
    }
    private var returnFade: Animation { .easeInOut(duration: 0.14).delay(0.18) }

    var body: some View {
        GeometryReader { proxy in
            let bounds = proxy.frame(in: .global)
            let button = source.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
            let target = menuFrame(from: button, in: proxy.size)
            ZStack {
                Color.clear
                    .ignoresSafeArea()
                    .contentShape(.rect)
                    .onTapGesture { draft.showsMenu = false }
                    .accessibilityHidden(true)

                AttachmentMenuSurface(
                    progress: expanded ? 1 : 0,
                    source: button, target: target,
                    closing: !draft.showsMenu, reduceMotion: reduceMotion
                ) {
                    ChatAttachmentMenu(draft: draft, compact: compact)
                        .fixedSize()
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { newSize in
                            let initial = size == .zero
                            size = newSize
                            if initial && draft.showsMenu {
                                withAnimation(motion) { expanded = true }
                            }
                        }
                }
                .opacity(draft.showsMenu || reduceMotion ? 1 : 0)
                .animation(returnFade, value: draft.showsMenu)
                .allowsHitTesting(draft.showsMenu)

                // The returning plus stays at the button. It only appears once
                // the glass has contracted, never halfway across the menu.
                if !reduceMotion {
                    ChatAttachmentButton.glyph
                        .position(x: button.midX, y: button.midY)
                        .opacity(draft.showsMenu ? 0 : 1)
                        .animation(returnFade, value: draft.showsMenu)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onChange(of: proxy.size) { _, _ in draft.cancelMenu() }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { draft.showsMenu = false }
        .onChange(of: draft.showsMenu) { _, open in
            guard !open else { return }
            withAnimation(motion, completionCriteria: .logicallyComplete) {
                expanded = false
            } completion: {
                draft.menuDidDisappear()
            }
        }
    }

    private func menuFrame(from button: CGRect, in bounds: CGSize) -> CGRect {
        guard size != .zero else { return button }
        let x = direction == .rightToLeft ? button.midX + 32 - size.width : button.midX - 32
        let bottom = min(bounds.height, button.maxY + (compact ? 0 : 10))
        return CGRect(x: max(12, min(x, bounds.width - size.width - 12)),
                      y: max(0, bottom - size.height), width: size.width, height: size.height)
    }
}

// One moving surface owns the icon and the rows. The leading edge stays near
// the button while the opposite corner moves out, then retraces that path.
@Animatable
private struct AttachmentMenuSurface<Content: View>: View {
    var progress: CGFloat
    let source: CGRect
    let target: CGRect
    let closing: Bool
    let reduceMotion: Bool
    @ViewBuilder let content: () -> Content

    var body: some View {
        let p = reduceMotion ? 1 : max(0, progress)
        let width = source.width + (target.width - source.width) * p
        let height = source.height + (target.height - source.height) * p
        let shape = RoundedRectangle(cornerRadius: 22 + 22 * p, style: .continuous)
        let scale = min(width / target.width, height / target.height)
        let surface = closing ? 1 : min(1, p * 3)
        Color.clear
            .frame(width: width, height: height)
            .overlay {
                content()
                    .scaleEffect(scale)
                    .opacity(max(0, min(1, (p - 0.16) * 1.8)))
            }
            .clipShape(shape)
            .glassEffect(.regular, in: shape)
            .opacity(reduceMotion ? progress : surface)
            .overlay {
                if !reduceMotion && !closing {
                    ChatAttachmentButton.glyph
                        .opacity(max(0, 1 - 2.8 * Double(p)))
                        .accessibilityHidden(true)
                }
            }
            .position(x: source.midX + (target.midX - source.midX) * p,
                      y: source.midY + (target.midY - source.midY) * p)
    }
}
