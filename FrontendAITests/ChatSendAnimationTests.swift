import Foundation
import Observation
import SwiftUI
import Synchronization
import Testing
@testable import FrontendAI

@MainActor
struct ChatSendAnimationTests {
    private let window = NSObject()
    private let otherWindow = NSObject()

    @Test
    func onlyFinitePositiveGeometryIsUsable() {
        #expect(geometry(CGRect(x: -20, y: -10, width: 40, height: 20)).isValid)
        for frame in [
            CGRect(x: 0, y: 0, width: 0, height: 44),
            CGRect(x: 0, y: 0, width: 44, height: 0),
            CGRect(x: CGFloat.infinity, y: 0, width: 44, height: 44),
            CGRect(x: 0, y: CGFloat.nan, width: 44, height: 44),
            CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 44)
        ] {
            #expect(!geometry(frame).isValid)
        }
    }

    @Test
    func sourceAndDestinationMustBelongToTheViewportWindow() {
        let coordinator = ChatSendAnimationCoordinator()
        coordinator.updateViewport(viewport())
        let message = sentMessage()
        coordinator.prepare(source: source(windowID: ObjectIdentifier(otherWindow)), existingMessageIDs: [], enabled: true)
        #expect(!coordinator.hides(message))
        #expect(coordinator.source == nil)
        #expect(!coordinator.hidesComposerText)
        coordinator.measure(message, at: destination())
        #expect(coordinator.flight == nil)

        let freshMessage = sentMessage()
        coordinator.prepare(source: source(), existingMessageIDs: [], enabled: true)
        #expect(coordinator.hides(freshMessage))
        coordinator.measure(freshMessage, at: geometry(destination().frame, windowID: ObjectIdentifier(otherWindow)))
        #expect(coordinator.flight == nil)
        #expect(!coordinator.hides(freshMessage))
        #expect(!freshMessage.sendAnimationPending)
        #expect(coordinator.source == nil)
        #expect(!coordinator.hidesComposerText)
    }

    @Test
    func unavailableInvalidAndOffscreenSourcesNeverHideMessages() {
        let message = sentMessage()
        let coordinator = ChatSendAnimationCoordinator()
        coordinator.prepare(source: source(), existingMessageIDs: [], enabled: true)
        #expect(!coordinator.hides(message))
        #expect(coordinator.source == nil)
        #expect(!coordinator.hidesComposerText)
        coordinator.updateViewport(viewport())
        coordinator.prepare(source: nil, existingMessageIDs: [], enabled: true)
        #expect(!coordinator.hides(message))
        #expect(coordinator.source == nil)
        #expect(!coordinator.hidesComposerText)
        for frame in [
            CGRect(x: 42, y: 680, width: 0, height: 44),
            CGRect(x: 42, y: 900, width: 306, height: 44)
        ] {
            coordinator.prepare(source: source(frame: frame), existingMessageIDs: [], enabled: true)
            #expect(!coordinator.hides(message))
            #expect(coordinator.source == nil)
            #expect(!coordinator.hidesComposerText)
        }
    }

    @Test
    func historyExistingIDsAssistantRowsAndDifferentTextCannotAcquireTheFlight() {
        let coordinator = ChatSendAnimationCoordinator()
        coordinator.updateViewport(viewport())
        let existing = sentMessage()
        coordinator.prepare(source: source(), existingMessageIDs: [existing.id], enabled: true)
        let wrongText = sentMessage("Another message")
        let history = ChatMessageModel(content: "Hello", isUser: true)
        let assistant = ChatMessageModel(content: "Hello", isUser: false, animatesSend: true)
        for message in [existing, wrongText, history, assistant] {
            #expect(!coordinator.hides(message))
            coordinator.measure(message, at: destination())
            #expect(coordinator.flight == nil)
        }
        let freshMessage = sentMessage()
        coordinator.measure(freshMessage, at: destination())
        #expect(coordinator.flight?.message.id == freshMessage.id)
    }

    @Test
    func acceptedMessageStaysHiddenUntilTheMatchingFlightFinishes() throws {
        let coordinator = preparedCoordinator()
        let message = sentMessage()
        #expect(coordinator.source?.text == "Hello")
        #expect(coordinator.source?.geometry == source().geometry)
        #expect(coordinator.hidesComposerText, "The pending overlay owns the outgoing draft before destination measurement")
        #expect(coordinator.hides(message))
        #expect(coordinator.needsGeometry(for: message))
        coordinator.measure(message, at: destination())
        let flight = try #require(coordinator.flight)
        #expect(flight.message.id == message.id)
        #expect(flight.destination == destination())
        #expect(coordinator.source == nil, "The measured flight replaces the pending source overlay")
        #expect(coordinator.hidesComposerText, "The composer remains hidden until its draft copy finishes crossfading")
        #expect(!message.sendAnimationPending)
        #expect(coordinator.hides(message))
        #expect(coordinator.needsGeometry(for: message))
        coordinator.releaseComposer(flight.id)
        #expect(!coordinator.hidesComposerText)
        #expect(coordinator.flight?.id == flight.id)
        #expect(coordinator.hides(message), "Releasing the composer must not reveal the destination row early")
        coordinator.finish(flight.id)
        #expect(coordinator.flight == nil)
        #expect(coordinator.source == nil)
        #expect(!coordinator.hidesComposerText)
        #expect(!coordinator.hides(message))
        #expect(!coordinator.needsGeometry(for: message))
        coordinator.measure(message, at: destination())
        #expect(coordinator.flight == nil, "Measuring the row again must not replay a completed send")
    }

    @Test
    func historyKeepsItsPreSendPositionUntilTheMatchingFlightStarts() throws {
        let coordinator = preparedCoordinator()
        let existingID = UUID()
        let newMessage = sentMessage()
        coordinator.recordHistoryTop(-240)
        coordinator.prepare(source: source(), existingMessageIDs: [existingID], enabled: true)
        coordinator.recordHistoryTop(-344)
        coordinator.measure(newMessage, at: destination())
        let flightID = try #require(coordinator.flight?.id)
        #expect(coordinator.historyStartY == -240)
        #expect(!coordinator.isNewHistoryRow(existingID))
        #expect(coordinator.isNewHistoryRow(newMessage.id))

        coordinator.releaseHistory(UUID())
        #expect(coordinator.historyStartY == -240)
        coordinator.releaseHistory(flightID)
        #expect(coordinator.historyStartY == nil)
        #expect(!coordinator.isNewHistoryRow(newMessage.id))
        #expect(coordinator.flight?.id == flightID)

        coordinator.prepare(source: source(), existingMessageIDs: [], enabled: true)
        #expect(coordinator.historyStartY == -344)
        coordinator.cancel()
        #expect(coordinator.historyStartY == nil)
    }

    @Test
    func invalidOrOffscreenDestinationsReleaseTheRow() {
        for frame in [
            CGRect(x: 180, y: 610, width: 0, height: 44),
            CGRect(x: 180, y: 610, width: CGFloat.infinity, height: 44),
            CGRect(x: 180, y: 900, width: 195, height: 44),
            CGRect(x: -2, y: 610, width: 195, height: 44),
            CGRect(x: 0, y: 0, width: 391, height: 44),
            CGRect(x: 0, y: 0, width: 195, height: 845)
        ] {
            let coordinator = preparedCoordinator()
            let message = sentMessage()
            #expect(coordinator.hides(message))
            coordinator.measure(message, at: geometry(frame))
            #expect(coordinator.flight == nil)
            #expect(!coordinator.hides(message))
            #expect(!message.sendAnimationPending)
            #expect(coordinator.source == nil)
            #expect(!coordinator.hidesComposerText)
        }
    }

    @Test
    func rejectingADestinationInvalidatesTheAlreadyHiddenRow() {
        let coordinator = preparedCoordinator()
        let message = sentMessage()
        let invalidated = Mutex(false)
        let hidden = withObservationTracking {
            coordinator.hides(message)
        } onChange: {
            invalidated.withLock { $0 = true }
        }
        #expect(hidden)
        coordinator.measure(message, at: geometry(CGRect(x: 20, y: 900, width: 200, height: 44)))
        #expect(!coordinator.hides(message))
        #expect(invalidated.withLock { $0 }, "Releasing the row must invalidate its opacity, not only consume a non-published flag")
    }

    @Test
    func imageBearingDraftsUseTheRealRowWithoutCreatingAFlight() {
        for text in [
            "![Preview](https://example.com/image.png)",
            "> ![Preview](https://example.com/image.png)",
            "- A preview: ![Preview](https://example.com/image.png)"
        ] {
            let coordinator = ChatSendAnimationCoordinator()
            coordinator.updateViewport(viewport())
            coordinator.prepare(source: source(text: text), existingMessageIDs: [], enabled: true)
            let message = sentMessage(text)
            #expect(coordinator.hides(message))
            coordinator.measure(message, at: destination())
            #expect(coordinator.flight == nil, "Images can finish loading after measurement, so they must use their real layout")
            #expect(!coordinator.hides(message))
            #expect(!message.sendAnimationPending)
            #expect(coordinator.source == nil)
            #expect(!coordinator.hidesComposerText)
            coordinator.measure(message, at: destination())
            #expect(coordinator.flight == nil)
        }
    }

    @Test
    func anInvalidRetargetCancelsTheFlightAndRevealsTheRealMessage() {
        let coordinator = preparedCoordinator()
        let message = sentMessage()
        coordinator.measure(message, at: destination())
        coordinator.measure(message, at: geometry(CGRect(x: 180, y: -100, width: 195, height: 44)))
        #expect(coordinator.flight == nil)
        #expect(!coordinator.hides(message))
        #expect(coordinator.source == nil)
        #expect(!coordinator.hidesComposerText)
    }

    @Test
    func changingWindowWidthOrOriginCancelsTheFlight() {
        let changedViewports = [
            geometry(CGRect(x: 0, y: 0, width: 844, height: 390)),
            geometry(CGRect(x: 20, y: 0, width: 390, height: 844)),
            geometry(CGRect(x: 0, y: 20, width: 390, height: 844)),
            geometry(CGRect(x: 0, y: 0, width: 390, height: 844), windowID: ObjectIdentifier(otherWindow))
        ]
        for changedViewport in changedViewports {
            let coordinator = preparedCoordinator()
            let message = sentMessage()
            coordinator.measure(message, at: destination())
            coordinator.updateViewport(changedViewport)
            #expect(coordinator.flight == nil)
            #expect(!coordinator.hides(message))
            #expect(coordinator.source == nil)
            #expect(!coordinator.hidesComposerText)
            #expect(coordinator.viewport == changedViewport)
        }
    }

    @Test
    func keyboardHeightChangesRetargetTheSameFlight() throws {
        let coordinator = preparedCoordinator()
        let message = sentMessage()
        coordinator.measure(message, at: destination())
        let initialFlight = try #require(coordinator.flight)
        coordinator.updateViewport(geometry(CGRect(x: 0, y: 0, width: 390, height: 540)))
        #expect(coordinator.flight?.id == initialFlight.id)
        let keyboardDestination = geometry(CGRect(x: 180, y: 430, width: 195, height: 44))
        coordinator.measure(message, at: keyboardDestination)
        let retargetedFlight = try #require(coordinator.flight)
        #expect(retargetedFlight.id == initialFlight.id)
        #expect(retargetedFlight.destination == keyboardDestination)
        #expect(retargetedFlight.source.geometry == initialFlight.source.geometry)
        #expect(coordinator.hides(message))
        #expect(coordinator.hidesComposerText)
        coordinator.finish(initialFlight.id)
        #expect(!coordinator.hides(message))
        #expect(!coordinator.hidesComposerText, "Finishing an interrupted handoff must restore the composer too")
        #expect(coordinator.source == nil)
    }

    @Test
    func scrollingDuringSendMovesTheFlightDestinationWithTheBubble() async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let testWindow = UIWindow(windowScene: scene)
        let windowID = ObjectIdentifier(testWindow)
        let coordinator = ChatSendAnimationCoordinator()
        coordinator.updateViewport(geometry(testWindow.bounds, windowID: windowID))
        coordinator.prepare(source: source(frame: CGRect(x: 10, y: 300, width: 240, height: 44), windowID: windowID),
                            existingMessageIDs: [], enabled: true)
        let message = sentMessage()
        var moveHistory: (() -> Void)?
        let host = UIHostingController(rootView:
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: 80)
                        Color.clear.frame(height: 60).id("scroll-target")
                        Text(message.content)
                            .frame(width: 100, height: 44)
                            .modifier(ChatMessageSendEffect(message: message))
                        Color.clear.frame(height: 600)
                    }
                }
                .frame(width: 300, height: 400)
                .coordinateSpace(name: ChatSendHistoryEffect.viewportSpace)
                .onAppear { moveHistory = { proxy.scrollTo("scroll-target", anchor: .top) } }
            }
            .environment(\.chatSendAnimation, coordinator)
        )
        testWindow.rootViewController = host
        testWindow.isHidden = false
        defer {
            testWindow.isHidden = true
            testWindow.rootViewController = nil
            coordinator.cancel()
        }
        host.view.layoutIfNeeded()
        for _ in 0..<20 where coordinator.flight == nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        let original = try #require(coordinator.flight)
        let scroll = try #require(moveHistory)
        scroll()
        for _ in 0..<20 where coordinator.flight?.destination == original.destination {
            try await Task.sleep(for: .milliseconds(10))
        }
        let adjusted = try #require(coordinator.flight)
        #expect(adjusted.id == original.id)
        #expect(abs(original.destination.frame.minY - adjusted.destination.frame.minY - 80) < 1)
    }

    @Test
    func staleCompletionCannotCancelANewerSend() throws {
        let coordinator = preparedCoordinator()
        let first = sentMessage()
        coordinator.measure(first, at: destination())
        let firstFlightID = try #require(coordinator.flight?.id)
        let second = sentMessage("Second")
        coordinator.prepare(source: source(text: "Second"), existingMessageIDs: [first.id], enabled: true)
        #expect(!coordinator.hides(first))
        #expect(coordinator.source?.text == "Second")
        #expect(coordinator.hidesComposerText)
        coordinator.releaseComposer(firstFlightID)
        #expect(coordinator.hidesComposerText, "A stale crossfade completion cannot reveal a newer pending draft")
        #expect(coordinator.source?.text == "Second")
        coordinator.measure(second, at: destination())
        let secondFlightID = try #require(coordinator.flight?.id)
        #expect(secondFlightID != firstFlightID)
        coordinator.finish(firstFlightID)
        coordinator.releaseComposer(firstFlightID)
        #expect(coordinator.flight?.id == secondFlightID)
        #expect(coordinator.hides(second))
        #expect(coordinator.hidesComposerText, "A stale completion cannot reveal the composer during a newer flight")
        coordinator.releaseComposer(secondFlightID)
        #expect(!coordinator.hidesComposerText)
        #expect(coordinator.flight?.id == secondFlightID)
        coordinator.finish(secondFlightID)
        #expect(!coordinator.hides(second))
        #expect(coordinator.source == nil)
    }

    @Test
    func reduceMotionDisablesPreparationAndCancelsAnExistingFlight() {
        let coordinator = preparedCoordinator()
        let first = sentMessage()
        coordinator.measure(first, at: destination())
        coordinator.prepare(source: source(), existingMessageIDs: [first.id], enabled: false)
        #expect(coordinator.flight == nil)
        #expect(!coordinator.hides(first))
        #expect(coordinator.source == nil)
        #expect(!coordinator.hidesComposerText)
        let second = sentMessage()
        #expect(!coordinator.hides(second))
        coordinator.measure(second, at: destination())
        #expect(coordinator.flight == nil)
        #expect(!second.sendAnimationPending)
    }

    @Test
    func interruptedFlightAndUnmeasuredPendingSendExpire() async throws {
        let active = preparedCoordinator()
        let flyingMessage = sentMessage()
        active.measure(flyingMessage, at: destination())
        #expect(active.hides(flyingMessage))
        #expect(active.hidesComposerText)
        let pending = preparedCoordinator()
        let unmeasuredMessage = sentMessage()
        #expect(pending.hides(unmeasuredMessage))
        #expect(pending.source?.text == "Hello")
        #expect(pending.hidesComposerText)
        try await Task.sleep(for: .milliseconds(850))
        #expect(active.flight == nil)
        #expect(!active.hides(flyingMessage))
        #expect(active.source == nil)
        #expect(!active.hidesComposerText)
        #expect(!pending.hides(unmeasuredMessage))
        #expect(pending.source == nil)
        #expect(!pending.hidesComposerText)
        pending.measure(unmeasuredMessage, at: destination())
        #expect(pending.flight == nil, "A late geometry callback must not restart an expired request")
        #expect(!unmeasuredMessage.sendAnimationPending)
    }

    private func preparedCoordinator() -> ChatSendAnimationCoordinator {
        let coordinator = ChatSendAnimationCoordinator()
        coordinator.updateViewport(viewport())
        coordinator.prepare(source: source(), existingMessageIDs: [], enabled: true)
        return coordinator
    }

    private func sentMessage(_ text: String = "Hello") -> ChatMessageModel {
        ChatMessageModel(content: text, isUser: true, animatesSend: true)
    }

    private func viewport() -> ChatSendGeometry {
        geometry(CGRect(x: 0, y: 0, width: 390, height: 844))
    }

    private func destination() -> ChatSendGeometry {
        geometry(CGRect(x: 180, y: 610, width: 195, height: 44))
    }

    private func source(text: String = "Hello", frame: CGRect = CGRect(x: 42, y: 680, width: 306, height: 44),
                        windowID: ObjectIdentifier? = nil) -> ChatSendSource {
        ChatSendSource(text: text, geometry: geometry(frame, windowID: windowID),
                       textLeadingInset: 14, textTrailingInset: 44, textVerticalInset: 10)
    }

    private func geometry(_ frame: CGRect, windowID: ObjectIdentifier? = nil) -> ChatSendGeometry {
        ChatSendGeometry(frame: frame, windowID: windowID ?? ObjectIdentifier(window))
    }
}
