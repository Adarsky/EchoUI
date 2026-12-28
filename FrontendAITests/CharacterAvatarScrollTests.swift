import Testing
import UIKit
@testable import FrontendAI

@MainActor
struct CharacterAvatarScrollTests {
    private func profile() throws -> (UIScrollView, CharacterAvatarScroll) {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let list = UIScrollView(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        list.contentInsetAdjustmentBehavior = .never
        list.contentSize = CGSize(width: 440, height: 1400)
        let insets = UIEdgeInsets(top: 36, left: 0, bottom: 12, right: 0)
        list.contentInset = insets
        list.contentOffset.y = -insets.top
        let motion = CharacterAvatarScroll()
        motion.hasPhoto = true
        let marker = CharacterAvatarScrollMarker.Marker()
        marker.motion = motion
        list.addSubview(marker)
        window.addSubview(list)
        return (list, motion)
    }

    @Test func nativeScrollingUpdatesThePortraitBeforeAnotherGestureOrSwiftUIPass() throws {
        let (list, motion) = try profile()
        let top = -list.adjustedContentInset.top
        list.contentOffset.y = top + 64
        #expect(motion.offset == 64)
        motion.handlePan(.began, velocity: 1500)
        list.contentOffset.y = top - 40
        #expect(motion.offset == -40)
        #expect(motion.revealed)
        list.contentOffset.y = top - 4
        #expect(!motion.revealed)
        motion.handlePan(.cancelled, velocity: 0)
    }

    @Test func portraitUsesTheNativeOffsetAndRestoresExistingInsetsWithReduceMotion() throws {
        let (list, motion) = try profile()
        let insets = list.contentInset
        motion.reduceMotion = true

        motion.move(to: true)
        let travel = list.contentInset.top - insets.top
        #expect(travel > 0)
        #expect(motion.revealed)
        motion.move(to: true)
        #expect(list.contentInset.top == insets.top + travel)
        list.contentOffset.y = -insets.top - travel / 2
        motion.scrolled()
        #expect(motion.offset == -travel / 2)
        motion.move(to: false)
        #expect(!motion.revealed)
        #expect(list.contentInset == insets)
        #expect(list.contentOffset.y == -insets.top)
    }

    @Test func flickReservesSpaceButDoesNotOpenBeforeReachingTheTop() throws {
        let (list, motion) = try profile()
        let top = -list.contentInset.top
        list.contentOffset.y = top + 219
        motion.scrolled()
        motion.handlePan(.began, velocity: 1500)
        list.contentOffset.y = top + 24
        motion.handlePan(.ended, velocity: 2468)
        #expect(!motion.revealed)
        #expect(list.contentOffset.y == top + 24)
        let inset = list.contentInset
        #expect(inset.top > -top)

        list.contentOffset.y = top - 12
        motion.scrolled()
        #expect(motion.revealed)
        #expect(motion.isFlick)
        // A second flick interrupts the first while the portrait is opening.
        motion.handlePan(.began, velocity: 440)
        list.contentOffset.y = top - 21
        motion.handlePan(.changed, velocity: 600)
        #expect(motion.revealed)
        motion.handlePan(.ended, velocity: 750)
        #expect(list.contentInset == inset)
        list.contentOffset.y = -inset.top
        motion.scrolled()
        motion.settled()
        #expect(motion.revealed)
        #expect(list.contentOffset.y == -inset.top)
    }

    @Test func interruptedFlickBelowTheTopGivesBackTheInset() throws {
        let (list, motion) = try profile()
        let insets = list.contentInset
        list.contentOffset.y = 25
        motion.scrolled()
        motion.handlePan(.began, velocity: 1500)
        motion.handlePan(.ended, velocity: 1500)
        #expect(list.contentInset.top > insets.top)
        motion.settled()
        #expect(!motion.revealed)
        #expect(list.contentInset == insets)
        #expect(list.contentOffset.y == 25)
    }

    @Test func crossingTheTriggerWhileHoldingDoesNotMoveTheList() throws {
        let (list, motion) = try profile()
        let top = -list.contentInset.top
        motion.handlePan(.began, velocity: 90)
        list.contentOffset.y = top - 35
        motion.handlePan(.changed, velocity: 90)
        #expect(motion.revealed)
        #expect(!motion.isFlick)
        #expect(list.contentOffset.y == top - 35)
        #expect(list.contentInset.top == -top)
        motion.handlePan(.cancelled, velocity: 0)
        #expect(!motion.revealed)
        #expect(list.contentInset.top == -top)
    }

    @Test func activePullCanCrossTheTopEvenFromDeepInTheList() {
        let pull = CharacterAvatarPull(start: 219, expanded: false, distance: 112)
        #expect(!pull.showsPhoto(at: 35, revealed: false))
        #expect(pull.target(at: 35, velocity: 400, revealed: false, cancelled: false) == .scroll)
        #expect(pull.target(at: 24, velocity: 2468, revealed: false, cancelled: false) == .expand)
        #expect(pull.showsPhoto(at: -40, revealed: false))
        #expect(pull.target(at: -105, velocity: 2500, revealed: true, cancelled: false) == .expand)
    }

    @Test func lightFlickDoesNotRequireHoldingPastTheThreshold() {
        let pull = CharacterAvatarPull(start: 0, expanded: false, distance: 112)
        #expect(pull.target(at: 0, velocity: 1100, revealed: false, cancelled: false) == .expand)
        // A short swipe on a 2x screen can end a single pixel before the top.
        #expect(pull.target(at: 0.5, velocity: 336, revealed: false, cancelled: false) == .expand)
        #expect(pull.target(at: -12, velocity: 450, revealed: false, cancelled: false) == .expand)
        #expect(pull.target(at: -12, velocity: 50, revealed: false, cancelled: false) == .scroll)
        #expect(pull.target(at: -65, velocity: 0, revealed: true, cancelled: true) == .scroll)
        #expect(pull.target(at: -65, velocity: -1200, revealed: true, cancelled: false) == .scroll)
    }

    @Test func briefFlickCanBeDeliveredInOneFrameButAHoldCannot() {
        let pull = CharacterAvatarPull(start: 0, expanded: false, distance: 112)
        #expect(pull.target(at: 0, velocity: 288, revealed: false, cancelled: false, panDuration: 0) == .expand)
        #expect(pull.target(at: -5, velocity: 264, revealed: false, cancelled: false, panDuration: 0.017) == .expand)
        #expect(pull.target(at: -5, velocity: 264, revealed: false, cancelled: false, panDuration: 0.18) == .scroll)
        #expect(pull.target(at: -5, velocity: 160, revealed: false, cancelled: false, panDuration: 0.017) == .scroll)
        let bounce = CharacterAvatarPull(start: -40, expanded: false, distance: 112)
        #expect(bounce.target(at: -41, velocity: 264, revealed: false, cancelled: false, panDuration: 0.017) == .scroll)
    }

    @Test func slowPullSnapsWhileHeldAndAllowsReversingBeforeRelease() {
        let pull = CharacterAvatarPull(start: 0, expanded: false, distance: 112)
        #expect(!pull.showsPhoto(at: -26, revealed: false))
        #expect(pull.showsPhoto(at: -33, revealed: false))
        #expect(pull.showsPhoto(at: -26, revealed: true))
        #expect(pull.target(at: -26, velocity: 0, revealed: true, cancelled: false) == .expand)
        #expect(!pull.showsPhoto(at: -6, revealed: true))
        #expect(pull.target(at: -6, velocity: 0, revealed: false, cancelled: false) == .scroll)
    }

    @Test func draggingFromExpandedKeepsMomentumBeyondTheCompactPosition() {
        let pull = CharacterAvatarPull(start: -112, expanded: true, distance: 112)
        #expect(pull.target(at: -105, velocity: 0, revealed: true, cancelled: false) == .expand)
        #expect(pull.target(at: -60, velocity: 0, revealed: true, cancelled: false) == .collapse)
        #expect(pull.target(at: -60, velocity: -1200, revealed: false, cancelled: false) == .scroll)
        #expect(pull.target(at: 70, velocity: 0, revealed: false, cancelled: false) == .scroll)
    }

    @Test func secondSwipeDuringABounceNeedsNewDownwardMotion() {
        let pull = CharacterAvatarPull(start: -88, expanded: false, distance: 112)
        #expect(pull.target(at: -52, velocity: -200, revealed: false, cancelled: false) == .scroll)
        #expect(pull.target(at: -109, velocity: 950, revealed: false, cancelled: false) == .expand)
    }
}
