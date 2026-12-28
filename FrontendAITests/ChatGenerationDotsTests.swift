import Testing
import UIKit
@testable import FrontendAI

struct ChatGenerationDotsTests {
    private let phone = CGSize(width: 402, height: 874)

    @Test func onlyMessagesWithoutABubbleNeedReadingAreas() {
        var style = ChatAppearanceSnapshot.defaultValue
        #expect(!style.needsReadingMask)
        style.userBubbleTransparent = true
        #expect(style.needsReadingMask)
        style.userBubbleTransparent = false
        style.botBubbleTransparent = true
        #expect(style.needsReadingMask)
        style.botBubbleTransparent = false
        style.botMessageFullWidth = true
        style.botMessageBubbleWidthRatio = 0.95
        #expect(!style.needsReadingMask)
        style.botMessageBubbleWidthRatio = 1
        #expect(style.needsReadingMask)
        style.botMessageFullWidth = false
        style.userMessageFullWidth = true
        style.userMessageBubbleWidthRatio = 1
        #expect(style.needsReadingMask)
    }

    @Test func fixedGridHasTrueZeroRadiiAndVaryingDotSizes() {
        let start = GenerationDotField(size: phone, seconds: 1.4, strength: 1)
        let next = GenerationDotField(size: phone, seconds: 3.2, strength: 1)
        #expect(start.columns == 50)
        #expect(start.rows == 109)
        var hidden = 0, moving = 0
        var sizes = Set<Int>()
        var biggest: CGFloat = 0
        for row in 0..<start.rows {
            for column in 0..<start.columns {
                let point = start.center(column: column, row: row)
                let radius = start.radius(at: point, column: column, row: row)
                sizes.insert(Int((radius * 10).rounded()))
                biggest = max(biggest, radius)
                if radius == 0 { hidden += 1 }
                if next.radius(at: point, column: column, row: row) != radius { moving += 1 }
            }
        }
        #expect(hidden > 300)
        #expect(moving > 1_000)
        #expect(sizes.count > 10)
        #expect(biggest > 1.9 && biggest < start.pitch / 2)
        #expect(start.center(column: 18, row: 25) == next.center(column: 18, row: 25))
        #expect(GenerationDotField(size: phone, seconds: 2, strength: 0).path().isEmpty)
    }

    @Test func renderBudgetStaysBoundedInLandscapeAndOnLargeDisplays() {
        for size in [CGSize.zero, CGSize(width: 874, height: 402), CGSize(width: 1_366, height: 1_024)] {
            let field = GenerationDotField(size: size, seconds: 0, strength: 1)
            #expect(field.rows * field.columns <= 11_000)
            if size == .zero { #expect(field.path().isEmpty) }
        }
    }

    @Test func rapidStopsAndRestartsPreservePositionAndDissolveCompletely() {
        var wave = GenerationDotEnvelope(at: 100)
        #expect(wave.strength(at: 100) == 0)
        let partial = wave.strength(at: 100.15)
        #expect(partial > 0 && partial < 1)
        wave.setRunning(false, at: 100.15)
        #expect(wave.strength(at: 100.15) == partial)
        let fading = wave.strength(at: 100.4)
        #expect(fading > 0 && fading < partial)
        wave.setRunning(true, at: 100.4)
        #expect(wave.strength(at: 100.4) == fading)
        #expect(wave.origin == 100)
        #expect(wave.strength(at: 101) == 1)
        wave.setRunning(false, at: 105)
        #expect(wave.strength(at: 105.5) < 0.5)
        #expect(wave.strength(at: 106) == 0)
    }

    @Test func inkContrastsWithShadowsHighlightsAndWallpaperDimming() {
        for value in stride(from: 0.0, through: 1.0, by: 0.01) {
            let ink = ChatGenerationPalette.color(for: SIMD3(repeating: value), tint: 0)
            #expect(abs(ink.x - value) > 0.45)
            #expect(ink.x == ink.y && ink.y == ink.z)
        }
        let gray = SIMD3<Double>(repeating: 0.85)
        let darkInk = ChatGenerationPalette.color(for: gray, tint: 0)
        let lightInk = ChatGenerationPalette.color(for: gray, tint: 0.65)
        #expect(darkInk.max() < 0.15 && darkInk.x == darkInk.y)
        #expect(lightInk.min() > 0.9 && lightInk.x == lightInk.z)
        let blue = ChatGenerationPalette.color(for: SIMD3(0.1, 0.18, 0.52), tint: 0.4)
        #expect(blue.x < blue.y && blue.y < blue.z)
        #expect(blue.z > 0.9)
    }

    @Test @MainActor func thePaletteKeepsDistinctHuesOnOppositeSidesOfAWallpaper() async throws {
        let wallpaper = UIGraphicsImageRenderer(size: CGSize(width: 80, height: 40)).image { canvas in
            UIColor.red.setFill()
            canvas.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
            UIColor.blue.setFill()
            canvas.fill(CGRect(x: 40, y: 0, width: 40, height: 40))
        }
        let palette = await ChatGenerationPalette.make(from: wallpaper, tint: 0.2)
        let map = try #require(palette?.cgImage)
        #expect(map.width == 32 && map.height == 16)
        let data = try #require(map.dataProvider?.data)
        let bytes = try #require(CFDataGetBytePtr(data))
        let left = map.bytesPerRow * 8 + 5 * 4
        let right = map.bytesPerRow * 8 + 27 * 4
        #expect(bytes[left] > bytes[left + 2])
        #expect(bytes[right + 2] > bytes[right])
    }
}
