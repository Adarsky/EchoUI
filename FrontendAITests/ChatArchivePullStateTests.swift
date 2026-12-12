import Testing
@testable import FrontendAI

struct ChatArchivePullStateTests {
    @Test func revealsOnlyAfterAPullPastTheTopEdge() {
        var pull = ChatArchivePullState()
        pull.begin(at: 0)
        #expect(pull.end(at: -35, isRevealed: false) == nil)

        pull.begin(at: 0)
        #expect(pull.end(at: -50, isRevealed: false) == .reveal)
        #expect(pull.end(at: -60, isRevealed: false) == nil)
    }

    @Test func doesNotRevealOnAScrollBackFromFartherDown() {
        var pull = ChatArchivePullState()
        pull.begin(at: 140)
        #expect(pull.end(at: -80, isRevealed: false) == nil)
    }

    @Test func hidesWhenScrollingUpFromTheRevealedRow() {
        var pull = ChatArchivePullState()
        pull.begin(at: 0)
        #expect(pull.end(at: 20, isRevealed: true) == nil)

        pull.begin(at: 20)
        #expect(pull.end(at: 32, isRevealed: true) == .hide)

        pull.begin(at: 100)
        #expect(pull.end(at: 60, isRevealed: true) == nil)
    }

    @Test func doesNotCountOverscrollLeftFromAPreviousGesture() {
        var pull = ChatArchivePullState()
        pull.begin(at: -40)
        #expect(pull.end(at: -55, isRevealed: false) == nil)
    }
}
