import SwiftUI
import Testing
import UIKit
@testable import FrontendAI

@MainActor
struct ChatMessageContextMenuLayoutTests {
    @Test
    func changingReplyHeightKeepsItsTopFixedWhileTheMenuHostCatchesUp() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let heading = "# The Cartographer's Last Map"
        let message = ChatMessageModel(content: heading, isUser: false)
        message.setStreaming(true)
        let probe = UIView()
        let host = UIHostingController(rootView:
            ChatMessageContextMenu(menu: { UIMenu() }) {
                ChatMessageBubble(message: message)
                    .background { MessageBoundsProbe(view: probe) }
            }
            .frame(width: 300, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        )
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        window.layoutIfNeeded()
        host.view.layoutIfNeeded()
        let surface = try #require(sequence(first: probe, next: { $0.superview }).first { view in
            view.interactions.contains { $0 is UIContextMenuInteraction }
        })
        let originalFrame = surface.frame
        let originalY = probe.convert(probe.bounds, to: window).minY
        let originalHeight = probe.bounds.height
        try #require(originalHeight > 0)

        message.appendChunk(String(repeating: "\n\nAnother paragraph of the story.", count: 10), to: 0)
        for _ in 0..<50 where probe.bounds.height < originalHeight + 100 {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(probe.bounds.height > originalHeight + 100)
        let grownHeight = probe.bounds.height

        // Recreate the frame before the outer chat row accepts the new height.
        // Lay out only the menu surface so its parent cannot correct it first.
        surface.frame = originalFrame
        surface.setNeedsLayout()
        surface.layoutIfNeeded()
        #expect(abs(probe.convert(probe.bounds, to: window).minY - originalY) < 1)

        message.setStreaming(false)
        message.replaceCurrentVariant(with: heading)
        for _ in 0..<50 where probe.bounds.height >= grownHeight - 100 {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(probe.bounds.height < grownHeight - 100)
        var staleFrame = originalFrame
        staleFrame.size.height = grownHeight
        surface.frame = staleFrame
        surface.setNeedsLayout()
        surface.layoutIfNeeded()
        #expect(abs(probe.convert(probe.bounds, to: window).minY - originalY) < 1)
    }

    private struct MessageBoundsProbe: UIViewRepresentable {
        let view: UIView

        func makeUIView(context: Context) -> UIView { view }
        func updateUIView(_ uiView: UIView, context: Context) {}
    }
}
