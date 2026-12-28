import CoreGraphics
import Testing
@testable import FrontendAI

struct AvatarTransitionTests {
    @Test(arguments: [60, 80, 120])
    func aFlickUsesEveryRefreshAndDoesNotJumpAcrossTheScreen(hz: Int) {
        var animation = AvatarTransition()
        animation.setExpanded(true, fast: true, animated: true)
        let step = 1 / Double(hz)
        var previous: CGFloat = 0
        for _ in 0..<(hz / 5) {
            animation.advance(by: step)
            let current = animation.pose.progress
            #expect(current > previous)
            // On a 440 pt display the old flick jumped 68 pt in one refresh.
            #expect((current - previous) * (440 - 114) <= 40 * 60 / CGFloat(hz))
            previous = current
        }
        #expect(!animation.isMoving)
        #expect(animation.pose == .photo)
    }

    @Test func switchingFrameRatesKeepsTheSameTiming() {
        var fixed = AvatarTransition()
        fixed.setExpanded(true, fast: false, animated: true)
        var variable = fixed
        for _ in 0..<4 {
            for _ in 0..<3 { fixed.advance(by: 1.0 / 60) }
            for _ in 0..<2 { variable.advance(by: 1.0 / 120) }
            variable.advance(by: 1.0 / 60)
            for _ in 0..<2 { variable.advance(by: 1.0 / 120) }
            #expect(abs(fixed.pose.progress - variable.pose.progress) < 0.0001)
        }
    }

    @Test func interruptionKeepsBothSizeAndMaskContinuous() {
        var animation = AvatarTransition()
        animation.setExpanded(true, fast: true, animated: true)
        animation.advance(by: 0.11)
        let halfway = animation.pose
        animation.setExpanded(false, fast: false, animated: true)
        #expect(animation.pose == halfway)
        animation.advance(by: 0.05)
        let reversing = animation.pose
        #expect(reversing.progress < halfway.progress)
        #expect(reversing.roundness > halfway.roundness)
        animation.setExpanded(true, fast: true, animated: true)
        #expect(animation.pose == reversing)
        animation.advance(by: 0.3)
        #expect(animation.pose == .photo)
        animation.setExpanded(false, fast: false, animated: true)
        animation.advance(by: 0.11)
        #expect(animation.pose.roundness == 1)
        #expect(animation.pose.progress > 0)
        animation.advance(by: 0.2)
        #expect(animation.pose == .circle)
    }

    @Test func reduceMotionSettlesImmediatelyEvenWhenEnabledMidTransition() {
        var animation = AvatarTransition()
        animation.setExpanded(true, fast: false, animated: true)
        animation.advance(by: 0.07)
        animation.setExpanded(true, fast: false, animated: false)
        #expect(animation.pose == .photo)
        #expect(!animation.isMoving)
        animation.setExpanded(false, fast: false, animated: false)
        #expect(animation.pose == .circle)
        #expect(!animation.isMoving)
    }

    @Test func returningToCurrentPhotoFadesEvenIfTheUserPullsAgain() {
        var animation = AvatarTransition()
        animation.setExpanded(true, fast: false, animated: false)
        animation.setExpanded(false, fast: false, animated: true)
        #expect(animation.outgoingOpacity == 1)
        animation.advance(by: 0.1)
        let halfway = animation.outgoingOpacity
        #expect(halfway > 0 && halfway < 1)
        animation.setExpanded(true, fast: true, animated: true)
        #expect(animation.outgoingOpacity == halfway)
        animation.advance(by: 0.04)
        #expect(animation.outgoingOpacity < halfway)
        animation.advance(by: 0.2)
        #expect(animation.outgoingOpacity == 0)
        // The next pull can arrive before a single closing frame was drawn.
        animation.setExpanded(false, fast: false, animated: true)
        animation.setExpanded(true, fast: true, animated: true)
        #expect(animation.isMoving)
        animation.advance(by: 0.2)
        #expect(animation.outgoingOpacity == 0)
        #expect(!animation.isMoving)
        animation.setExpanded(false, fast: false, animated: false)
        #expect(animation.outgoingOpacity == 0)
    }

    @Test func upwardFlickCarriesTheClosingPortraitWithTheList() {
        func layout(_ y: CGFloat, _ pose: AvatarTransition.Pose) -> AvatarLayout {
            AvatarLayout(row: CGRect(x: 20, y: 152 - y, width: 400, height: 220),
                         width: 440, inset: 0, offset: y, pose: pose, reduceMotion: false, direction: 1)
        }
        let resting = layout(0, .photo)
        #expect(layout(1.0 / 3, .circle).image.width == 114)
        let moving = layout(130, .photo)
        #expect(moving.image == resting.image.offsetBy(dx: 0, dy: -130))
        #expect(moving.opacity == 1)
        var animation = AvatarTransition()
        animation.setExpanded(true, fast: false, animated: false)
        animation.setExpanded(false, fast: false, animated: true)
        animation.advance(by: 0.05)
        let closing = layout(130, animation.pose)
        #expect(closing.image.width > 330)
        #expect(closing.opacity > 0.7)
        #expect(closing.cameraOpacity == 0)
        #expect(layout(130, .circle).opacity == 0)
    }
}
