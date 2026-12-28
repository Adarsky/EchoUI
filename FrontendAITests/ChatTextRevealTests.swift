import Foundation
import Testing
import UIKit
@testable import FrontendAI

struct ChatTextRevealTests {
    @Test
    func appendsOnlyFadeNewTextAndKeepEarlierTiming() {
        var state = ChatTextRevealState()
        state.update("Existing text. ", enabled: false, now: 0)
        state.update("Existing text. First", enabled: true, now: 1)
        #expect(state.spans.count == 1)
        #expect(state.spans.first?.range == 15..<20)
        state.update("Existing text. First second", enabled: true, now: 1.1)
        #expect(state.spans.first?.start == 1)
        #expect(state.spans.last?.range == 20..<27)
        #expect(ChatTextRevealState.opacity(at: 1.2, start: 1) > 0)
        #expect(ChatTextRevealState.opacity(at: 1.4, start: 1) > 0.99)
        state.update(state.text, enabled: true, now: 2)
        #expect(state.spans.isEmpty)
    }

    @Test
    func idleStyleChangesAndDisabledMotionDoNotReplayText() {
        var state = ChatTextRevealState()
        state.update("Hello", enabled: true, now: 0)
        state.update("Hello", enabled: true, now: 0.2)
        #expect(state.spans.first?.start == 0)
        state.update("Hello", enabled: false, now: 0.2)
        #expect(state.spans.isEmpty)
        state.update("Hello", enabled: true, now: 0.3)
        #expect(state.spans.isEmpty)
    }

    @Test
    func unicodeEditsAndLargeBatchesHaveSafeBoundedRanges() {
        var state = ChatTextRevealState()
        state.update("👩🏽‍💻 café ", enabled: false, now: 0)
        state.update("👩🏽‍💻 café 日本語", enabled: true, now: 1)
        #expect(state.spans.first?.range == 13..<16)
        state.update("Short", enabled: true, now: 1.1)
        #expect(state.spans.allSatisfy { $0.range.upperBound <= 5 })
        state.update(String(repeating: "some words ", count: 10_000), enabled: true, now: 1.2)
        #expect(state.spans.count <= 12)
        for index in 0..<100 { state.update(state.text + "x", enabled: true, now: 1.3 + Double(index) * 0.001) }
        #expect(state.spans.count <= 48)
    }

    @Test @MainActor
    func onlyNewlySentUserMessagesAnimateOnce() {
        let sent = ChatMessageModel(content: "Hello", isUser: true, animatesSend: true)
        #expect(sent.consumeSendAnimation())
        #expect(!sent.consumeSendAnimation())
        let history = ChatMessageModel(content: "Hello", isUser: true)
        #expect(!history.consumeSendAnimation())
        let reply = ChatMessageModel(content: "Hello", isUser: false, animatesSend: true)
        #expect(!reply.consumeSendAnimation())
    }

    @Test @MainActor
    func streamingFadeDefaultsOnAndKeepsAnExplicitOptOut() throws {
        let suite = "ChatTextRevealTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: "chatMessageTextFadeInEnabled")
        #expect(ChatAppearanceSnapshot.global(defaults: defaults).messageTextFadeInEnabled)
        defaults.set(false, forKey: ChatAppearanceStorageKeys.messageTextFadeInEnabled)
        #expect(!ChatAppearanceSnapshot.global(defaults: defaults).messageTextFadeInEnabled)
        var appearance = ChatAppearanceSnapshot.defaultValue
        appearance.messageTextFadeInEnabled = false
        let encoded = try JSONEncoder().encode(appearance)
        #expect(try !JSONDecoder().decode(ChatAppearanceSnapshot.self, from: encoded).messageTextFadeInEnabled)
    }

    @Test @MainActor
    func nativeTextFadesFreshRangesWithoutDisablingSelection() throws {
        let view = ChatMarkdownParagraphView().textView
        #expect(view.textLayoutManager != nil)
        view.frame = CGRect(x: 0, y: 0, width: 300, height: 100)
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.attributedText = NSAttributedString(string: "Existing text. New words.", attributes: [
            .font: UIFont.preferredFont(forTextStyle: .body)
        ])
        var state = ChatTextRevealState()
        let now = ProcessInfo.processInfo.systemUptime
        state.update("Existing text. ", enabled: false, now: now)
        state.update(view.text, enabled: true, now: now)
        view.updateReveal(state)
        view.layoutIfNeeded()
        let mask = try #require(view.layer.mask)
        let part = try #require(mask.sublayers?.last)
        let animation = try #require(part.animation(forKey: "streaming-fade") as? CABasicAnimation)
        #expect(animation.keyPath == "opacity")
        #expect((animation.fromValue as? Double ?? 1) < 1)
        #expect(animation.toValue as? Double == 1)
        #expect(animation.duration > 0)
        #expect(view.isSelectable)
        state.update(view.text, enabled: false, now: now)
        view.updateReveal(state)
        view.layoutIfNeeded()
        #expect(view.layer.mask == nil)
    }
}
