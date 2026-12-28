import Foundation
import Testing
@testable import FrontendAI

struct TokenUsageWaveTests {
    private let size = CGSize(width: 400, height: 50)

    @Test(arguments: [1.0, 2.0, 3.0])
    func lowUsageKeepsAnUnbrokenBandAndStillCorners(scale: Double) {
        for fraction in [1.0 / 1_048_576, 24_556.0 / 1_048_576, 0.06] {
            let wave = TokenUsageWave(size: size, fraction: fraction, scale: scale)
            var thinnest = Double.infinity
            var thickest = 0.0
            var edgeDrift = 0.0
            for frame in 0..<120 {
                let phase = Double(frame) * 0.1
                for x in stride(from: 1.0, through: size.width, by: 2) {
                    let y = wave.surface(at: x, phase: phase).y
                    thinnest = min(thinnest, size.height - y)
                    thickest = max(thickest, size.height - y)
                    if min(x, size.width - x) <= TokenUsageWave.cornerRadius {
                        edgeDrift = max(edgeDrift, abs(y - wave.level))
                    }
                }
            }
            #expect(thinnest * scale >= 1)
            #expect(thinnest >= wave.depth * 0.7)
            #expect(thickest <= wave.depth * 1.3)
            #expect(thickest > thinnest)
            #expect(edgeDrift == 0)
        }
    }

    @Test
    func zeroIsEmptyAndFullDoesNotOverflow() {
        let empty = TokenUsageWave(size: size, fraction: 0, scale: 3)
        let full = TokenUsageWave(size: size, fraction: 1.02, scale: 3)
        #expect(empty.depth == 0)
        #expect(empty.amplitude == 0)
        #expect(full.depth == Double(size.height))
        #expect(full.amplitude == 0)
    }

    @Test
    func speedIncreasesWithoutJumpingWhenTheModelChanges() {
        let slow = TokenUsageWave.speed(for: 24_556.0 / 1_048_576)
        let medium = TokenUsageWave.speed(for: 0.5)
        let fast = TokenUsageWave.speed(for: 0.95)
        #expect(slow > 0 && slow < medium && medium < fast)
        var motion = TokenUsageWave.Motion()
        let start = Date.now
        let changed = start.addingTimeInterval(600)
        motion.setSpeed(slow, at: start)
        let previous = motion.phase(at: changed)
        motion.setSpeed(fast, at: changed)
        #expect(motion.phase(at: changed) == previous)
        #expect(motion.phase(at: changed.addingTimeInterval(1)) == previous + fast)
        motion.setSpeed(0, at: changed.addingTimeInterval(1))
        #expect(motion.phase(at: changed.addingTimeInterval(90)) == previous + fast)
    }
}
