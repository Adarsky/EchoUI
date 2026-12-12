import SwiftUI

struct ChatBranchMenuItem: Identifiable {
    let id: Namespace.ID
    var frame: CGRect
    let date: Date
    let openChat: () -> Void
}

@Observable
final class ChatBranchMenu {
    var item: ChatBranchMenuItem?
}

struct ChatBranchMenuHost: ViewModifier {
    @State private var menu = ChatBranchMenu()

    func body(content: Content) -> some View {
        content
            .environment(menu)
            .allowsHitTesting(menu.item == nil)
            .accessibilityHidden(menu.item != nil)
            .overlay {
                if let item = menu.item {
                    ChatBranchConfirmation(item: item, dismiss: { menu.item = nil })
                        .id(item.id)
                }
            }
    }
}

private struct ChatBranchConfirmation: View {
    let item: ChatBranchMenuItem
    let dismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .body) private var panelWidth = 240.0
    @State private var panelHeight: CGFloat = 0
    @State private var isExpanded = false

    var body: some View {
        GeometryReader { geometry in
            let bounds = geometry.frame(in: .global)
            let source = item.frame.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
            let width = min(panelWidth, max(0, bounds.width - 24))
            let target = CGRect(
                x: max(0, min(source.midX - width / 2, bounds.width - width)),
                y: max(0, min(source.midY - panelHeight / 2, bounds.height - panelHeight)),
                width: width, height: panelHeight
            )

            ZStack {
                Color.clear
                    .ignoresSafeArea()
                    .contentShape(.rect)
                    .onTapGesture(perform: collapse)
                    .accessibilityHidden(true)

                BranchMorphSurface(progress: isExpanded ? 1 : 0, source: source, target: target) { progress in
                    ZStack {
                        ChatBranchBadge(date: item.date)
                            .fixedSize()
                            .foregroundStyle(Color.accentColor)
                            .opacity(max(0, 1 - 3 * Double(progress)))
                            .accessibilityHidden(true)
                        confirmation
                            .frame(width: width)
                            .fixedSize(horizontal: false, vertical: true)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                                let firstLayout = panelHeight == 0
                                panelHeight = height
                                if firstLayout {
                                    withAnimation(morphAnimation) { isExpanded = true }
                                }
                            }
                            .opacity(max(0, (Double(progress) - 0.45) / 0.55))
                            .allowsHitTesting(isExpanded && progress > 0.9)
                            .accessibilityHidden(!isExpanded)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, collapse)
    }

    private var confirmation: some View {
        VStack(spacing: 16) {
            Text("Open the original chat?")
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Button("Open Chat", role: .confirm) {
                dismiss()
                item.openChat()
            }
            .buttonStyle(.borderedProminent)
            .buttonSizing(.flexible)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
        }
        .padding(16)
        .padding(.top, 4)
    }

    private var morphAnimation: Animation? {
        reduceMotion ? nil : .smooth(duration: 0.4)
    }

    private func collapse() {
        guard isExpanded else { return }
        withAnimation(morphAnimation, completionCriteria: .removed) {
            isExpanded = false
        } completion: {
            dismiss()
        }
    }
}

// Interpolate the actual glass bounds and its contents on the same animation clock.
@Animatable
private struct BranchMorphSurface<Content: View>: View {
    var progress: CGFloat
    let source: CGRect
    let target: CGRect
    @ViewBuilder let content: (CGFloat) -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: interpolate(source.height / 2, 32))
        Color.clear
            .frame(width: interpolate(source.width, target.width),
                   height: interpolate(source.height, target.height))
            .overlay { content(progress) }
            .clipShape(shape)
            .glassEffect(.regular, in: shape)
            .position(x: interpolate(source.midX, target.midX), y: interpolate(source.midY, target.midY))
    }

    private func interpolate(_ start: CGFloat, _ end: CGFloat) -> CGFloat {
        start + (end - start) * progress
    }
}
