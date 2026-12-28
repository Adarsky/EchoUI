import SwiftUI
import Testing
import UIKit
@testable import FrontendAI

@MainActor
struct ChatMathScrollTests {
    private static let sample = #"""
        100+7

        ### The Quadratic Formula

        For a quadratic equation $ax^2 + bx + c = 0$, the solutions are given by:

        $$x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}$$

        The **discriminant** $\Delta = b^2 - 4ac$ tells us about the nature of the roots:

        | Condition | Roots |
        |-----------|-------|
        | $\Delta > 0$ | Two distinct real roots |
        | $\Delta = 0$ | One repeated real root |
        | $\Delta < 0$ | Two complex conjugate roots |

        For example, for $x^2 - 5x + 6 = 0$, we have:

        $$\Delta = (-5)^2 - 4(1)(6) = 25 - 24 = 1 > 0$$

        So the roots are real and distinct:

        $$x = \frac{5 \pm 1}{2} \implies x = 3 \text{ or } x = 2$$

        You can also use LaTeX for inline expressions like $e^{i\pi} + 1 = 0$, matrices:

        $$\begin{pmatrix}a & b \\ c & d\end{pmatrix}$$

        or even multi-line equations:

        $$\begin{aligned}
        \int_0^\infty e^{-x^2}\, dx &= \frac{\sqrt{\pi}}{2} \\
        \sum_{n=1}^\infty \frac{1}{n^2} &= \frac{\pi^2}{6}
        \end{aligned}$$
        """#

    // One window at a time. Start with the original 380 pt benchmark so
    // a targeted test run still measures its first encounter with math.
    @Test(.serialized, arguments: [380, 312, 190])
    func scrollThroughSavedEquations(width: Int) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let messages = (1...10).map { index in
            ChatMessageModel(content: Self.sample.replacing("100+7", with: "Example \(index) $y_\(index)$"), isUser: false)
        }
        let host = UIHostingController(rootView:
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    Color.clear.frame(height: 1_200)
                    ForEach(messages) { message in
                        ChatMessageBubble(message: message).frame(width: CGFloat(width), alignment: .leading)
                    }
                }
            }
            .environment(\.chatAppearance, .defaultValue)
            .dynamicTypeSize(.large)
            .environment(\.colorScheme, .dark)
            .background(.black)
        )
        host.safeAreaRegions = []
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        window.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        func find(_ view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView, scroll.bounds.height > 450 { return scroll }
            for child in view.subviews {
                if let result = find(child) { return result }
            }
            return nil
        }
        let scroll = try #require(find(host.view))
        let driver = ScrollDriver(scroll: scroll)
        for pass in 1...2 {
            let start = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
            let intervals = await driver.run(forward: pass == 1)
            let cpu = Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - start) / 1e6
            let times = intervals.sorted()
            try #require(times.count == 150)
            print("Math scroll \(width) pt pass \(pass) CPU ms \(cpu), p95 \(times[142]), worst \(times[149]), >25ms \(times.filter { $0 > 25 }.count), y \(scroll.contentOffset.y)")
            #expect(abs(scroll.contentOffset.y - (pass == 1 ? 9000 : 0)) < 1)
        }
        scroll.contentOffset.y = 1200
        try await Task.sleep(for: .milliseconds(300))
        // Confirm that the timed path actually mounted the stored equations
        // without allocating a text view for every inline paragraph.
        func findExample(in view: UIView) -> ChatSavedMathView.Paragraph? {
            if let paragraph = view as? ChatSavedMathView.Paragraph,
               paragraph.accessibilityLabel == "Example 1 $y_1$" { return paragraph }
            for child in view.subviews {
                if let result = findExample(in: child) { return result }
            }
            return nil
        }
        let example = try #require(findExample(in: scroll))
        #expect(example.selection == nil)
        #expect(!example.bounds.isEmpty)
        #expect(example.bounds.width <= CGFloat(width))
        let image = UIGraphicsImageRenderer(bounds: host.view.bounds).pngData { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        Attachment.record(image, named: "Scrolled equations \(width) pt.png")
    }

    @MainActor
    private final class ScrollDriver {
        let scroll: UIScrollView
        var forward = true
        var last: CFTimeInterval?
        var intervals = [Double]()
        var done: CheckedContinuation<[Double], Never>?

        init(scroll: UIScrollView) { self.scroll = scroll }

        func run(forward: Bool) async -> [Double] {
            self.forward = forward
            intervals.removeAll(keepingCapacity: true)
            last = nil
            return await withCheckedContinuation { continuation in
                done = continuation
                let link = CADisplayLink(target: self, selector: #selector(step))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
                link.add(to: .main, forMode: .common)
            }
        }

        @objc private func step(_ link: CADisplayLink) {
            let now = CACurrentMediaTime()
            if let last { intervals.append((now - last) * 1000) }
            last = now
            if intervals.count == 150 {
                link.invalidate()
                done?.resume(returning: intervals)
                done = nil
                return
            }
            let index = forward ? intervals.count + 1 : 149 - intervals.count
            scroll.contentOffset.y = CGFloat(index * 60)
        }
    }
}
