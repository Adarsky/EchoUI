import Testing
@testable import FrontendAI

struct ChatArchivePullStateTests {
    @Test func revealsOnlyAfterAPullPastTheTopEdge() {
        var pull = ChatArchivePullState()
        pull.begin(at: 0, isRevealed: false)
        #expect(pull.end(at: -35, willDecelerate: true) == nil)
        #expect(pull.update(at: -60) == nil)
        #expect(!pull.isReady)

        pull.begin(at: 0, isRevealed: false)
        #expect(pull.end(at: -50, willDecelerate: true) == .reveal)
        #expect(pull.update(at: 45) == nil)
        #expect(pull.end(at: -60, willDecelerate: false) == nil)
    }

    @Test func progressShowsWhenToReleaseAndToleratesASmallReversal() {
        var pull = ChatArchivePullState()
        pull.begin(at: 0, isRevealed: false)
        #expect(pull.update(at: -24) == nil)
        #expect(pull.progress == 0.5)
        #expect(!pull.isReady)
        #expect(pull.update(at: -48) == nil)
        #expect(pull.isReady)
        #expect(pull.update(at: -43) == nil)
        #expect(pull.progress == 1)
        #expect(pull.end(at: -41, willDecelerate: true) == .reveal)
        #expect(pull.progress == 0)
    }

    @Test func pullingBackOrCancellingClearsReadiness() {
        var pull = ChatArchivePullState()
        pull.begin(at: 0, isRevealed: false)
        #expect(pull.update(at: -72) == nil)
        #expect(pull.isReady)
        #expect(pull.update(at: -26) == nil)
        #expect(!pull.isReady)
        #expect(pull.end(at: -26, willDecelerate: false) == nil)

        pull.begin(at: 0, isRevealed: false)
        #expect(pull.update(at: -60) == nil)
        pull.cancel()
        #expect(pull.progress == 0)
        #expect(pull.end(at: -60, willDecelerate: false) == nil)
    }

    @Test func doesNotRevealOnAScrollBackFromFartherDown() {
        var pull = ChatArchivePullState()
        pull.begin(at: 140, isRevealed: false)
        #expect(pull.update(at: -80) == nil)
        #expect(pull.progress == 0)
        #expect(pull.end(at: -80, willDecelerate: false) == nil)
    }

    @Test func hidesWhenScrollingUpFromTheRevealedRow() {
        var pull = ChatArchivePullState()
        pull.begin(at: 0, isRevealed: true)
        #expect(pull.end(at: 20, willDecelerate: false) == nil)

        pull.begin(at: 20, isRevealed: true)
        #expect(pull.end(at: 32, willDecelerate: false) == .hide)

        pull.begin(at: 100, isRevealed: true)
        #expect(pull.end(at: 60, willDecelerate: false) == nil)
    }

    @Test func hidesOnceBeforeTheListBouncesBack() {
        var pull = ChatArchivePullState()
        pull.begin(at: 0, isRevealed: true)
        #expect(pull.update(at: 30) == .hide)
        #expect(pull.update(at: 50) == nil)
        #expect(pull.end(at: 10, willDecelerate: true) == nil)
        #expect(!pull.isTracking)
    }

    @Test func hidesWhenAFlickCrossesTheThresholdDuringDeceleration() {
        var pull = ChatArchivePullState()
        pull.begin(at: 0, isRevealed: true)
        #expect(pull.end(at: 14, willDecelerate: true) == nil)
        #expect(pull.update(at: 26) == .hide)
        #expect(!pull.isTracking)
    }

    @Test func doesNotCountOverscrollLeftFromAPreviousGesture() {
        var pull = ChatArchivePullState()
        pull.begin(at: -40, isRevealed: false)
        #expect(pull.end(at: -55, willDecelerate: false) == nil)
    }
}
