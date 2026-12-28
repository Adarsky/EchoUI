import SwiftUI
import Testing
import UIKit
@testable import FrontendAI

@MainActor
struct ChatMarkdownTableLayoutTests {
    @Test(arguments: [DynamicTypeSize.large, .accessibility3], [false, true])
    func mixedMathAndTextUseOneContinuousRulePerRow(size: DynamicTypeSize, saved: Bool) throws {
        let source = #"""
            | Condition | Roots |
            |-----------|-------|
            | $\Delta > 0$ | Two distinct real roots |
            | $\Delta = 0$ | One repeated real root |
            | $\Delta < 0$ | Two complex conjugate roots |
            """#
        let block = try #require(ChatMarkdownParser.parse(source).first)
        guard case .table(let columns) = block.kind else {
            Issue.record("Expected a table")
            return
        }
        try #require(block.children.count == 4)
        let table = ChatMarkdownTableView(rows: block.children, columns: columns)
            .dynamicTypeSize(size)
            .environment(\.chatUsesSavedMath, saved)
            .environment(\.layoutDirection, .leftToRight)
            .frame(width: 280, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

        // Exercise both the live TextKit cell and the saved equation image.
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: table)
        host.safeAreaRegions = []
        host.overrideUserInterfaceStyle = .dark
        host.view.backgroundColor = .clear
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        window.layoutIfNeeded()
        host.view.layoutIfNeeded()
        let scale = host.view.traitCollection.displayScale
        let width = Int(280 * scale)
        let height = Int(host.view.bounds.height * scale)
        let mask = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        mask.translateBy(x: 0, y: CGFloat(height))
        mask.scaleBy(x: scale, y: -scale)
        host.view.layer.render(in: mask)
        let pixels = try #require(mask.data?.assumingMemoryBound(to: UInt8.self))
        // The left cell inset contains only the row background and separator.
        // Each separator should continue through both columns at the same height.
        let inset = Int(3 * scale)
        func alpha(_ x: Int, _ y: Int) -> Int { Int(pixels[y * mask.bytesPerRow + x * 4 + 3]) }
        var separators: [Int] = []
        for y in inset..<(height - inset) {
            let level = alpha(inset, y)
            guard level > max(alpha(inset, y - inset), alpha(inset, y + inset)) + 4 else { continue }
            if let last = separators.last, y - last <= inset { continue }
            separators.append(y)
            #expect((inset..<(width - inset)).allSatisfy { abs(alpha($0, y) - level) <= 2 })
        }
        #expect(separators.count == 4)
    }
}
