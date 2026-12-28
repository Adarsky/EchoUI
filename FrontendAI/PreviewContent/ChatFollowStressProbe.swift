#if DEBUG
import SwiftUI

enum ChatFollowStressProfile: String {
    case slow, medium, fast, variable, interrupt

    static let requested = ProcessInfo.processInfo.environment["CHAT_FOLLOW_STRESS"].flatMap(Self.init(rawValue:))

    static let examples = #"""
        **Geometry** · The squared distance from the origin is $x^2 + y^2$.

        **Algebra** · For $a \ne 0$, the quadratic formula gives both roots.

        $$x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}$$

        **Calculus** · The area under the line $y = x$ from zero to one is a triangle.

        $$\int_0^1 x\,dx = \frac{1}{2}$$
        """#

    // Gaps between animations let XCTest schedule the gesture. A second
    // cadence exercises contact while several animations overlap.
    private static let gestureInterval: TimeInterval = {
        switch ProcessInfo.processInfo.environment["CHAT_GESTURE_BATCH_MS"] {
        case "400": 0.4
        case "125": 0.125
        default: 1.0 / 30
        }
    }()

    var batchInterval: TimeInterval { self == .interrupt ? Self.gestureInterval : 1.0 / 30 }

    // Four wall-clock seconds. A slow frame catches up in one batch, like a transport flush.
    func tokenCount(at seconds: TimeInterval) -> Int {
        let rates: [Int]
        switch self {
        case .slow: rates = [5, 5, 5, 5]
        case .medium: rates = [60, 60, 60, 60]
        case .fast: rates = [3000, 3000, 3000, 3000]
        case .variable: rates = [3, 3000, 12, 60]
        case .interrupt: return Int(min(seconds, 30) * 200)
        }
        return rates.enumerated().reduce(0) { count, segment in
            let fraction = min(1, max(0, seconds - Double(segment.offset)))
            return count + Int(fraction * Double(segment.element))
        }
    }

    // Deliberately split both kinds of math across simulated tokenizer boundaries.
    static let tokens = [
        "**Area**", " of", " a", " square", " is", " $", "x", "^2", "$.", "\n\n",
        "Half", " a", " unit", " is", "\n\n", "$$", "\\frac", "{1}", "{2}", "$$", "\n\n"
    ] + Array(repeating: [
        "Draw", " a", " line", " from", " the", " origin", " to", " the", " point", ". ",
        "Now", " add", " the", " two", " legs", " of", " the", " triangle", ". "
    ], count: 10).flatMap { $0 } + ["\n\n"]
}

/// Keep sampling and streaming inside the app. Querying the accessibility tree at each
/// frame would both miss jumps and change the timing of the workload being measured.
struct ChatFollowStressProbe: UIViewRepresentable {
    let profile: ChatFollowStressProfile
    let reply: ChatMessageModel
    @Binding var status: String
    let finish: () -> Void

    func makeUIView(context: Context) -> Monitor { Monitor(self) }
    func updateUIView(_ uiView: Monitor, context: Context) {}

    final class Monitor: UIView {
        private let test: ChatFollowStressProbe
        private var link: CADisplayLink?
        private weak var scroll: UIScrollView?
        private weak var historyLayer: CALayer?

        private var contentShift: CGFloat {
            guard let historyLayer, let presented = historyLayer.presentation() else { return 0 }
            return presented.transform.m42 - historyLayer.transform.m42
        }
        private var start: TimeInterval?
        private var previousTime: TimeInterval = 0
        private var lastBatch: TimeInterval = 0
        private var summaryTime: TimeInterval?
        private var ready = false
        private var nextToken = 0
        private var dragging = false
        private var trackingTouch = false
        private var travelAtTap: CGFloat?
        private var handoffAnchor: (line: Line, y: CGFloat)?
        private let contact = ContactObserver()
        private var contactAnchor: (line: Line, y: CGFloat)?
        private var readingStart: TimeInterval?
        private var readingHeight: CGFloat = 0
        private var previousLines: [Line: CGPoint] = [:]
        private var readingLines: [Line: CGPoint] = [:]
        private var report = Report()

        init(_ test: ChatFollowStressProbe) {
            self.test = test
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            link?.invalidate()
            contact.view?.removeGestureRecognizer(contact)
            scroll?.panGestureRecognizer.removeTarget(self, action: #selector(drag))
            scroll = nil
            historyLayer = nil
            guard window != nil else { return }
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        @objc private func drag(_ gesture: UIPanGestureRecognizer) {
            guard ready || test.profile == .interrupt,
                  gesture.state == .began || gesture.state == .changed else { return }
            ready = true
            dragging = true
        }

        @objc private func tick(_ link: CADisplayLink) {
            guard let window else { return }
            let now = link.timestamp
            guard let start else {
                // Begin with several already typeset lines, including in the slow scenario.
                test.reply.appendChunk(ChatFollowStressProfile.examples + "\n\n", to: 0)
                self.start = now + 0.7
                return
            }
            let elapsed = now - start
            guard elapsed >= 0 else { return }
            if scroll == nil {
                scroll = chatScroll(in: window)
                scroll?.panGestureRecognizer.addTarget(self, action: #selector(drag))
                if test.profile == .interrupt {
                    contact.cancelsTouchesInView = false
                    contact.delaysTouchesEnded = false
                    contact.monitor = self
                    scroll?.addGestureRecognizer(contact)
                }
            }
            guard let scroll else {
                if elapsed > 1 { complete() }
                return
            }
            if test.profile == .interrupt, dragging, scroll.isDragging, report.handoffFrames < 5 {
                recordTouch(in: scroll, lines: visibleLines(in: scroll, window: window))
            }
            if ready, !dragging {
                let words = ["\n\nWe", " can", " now", " check", " the", " result", "."]
                if now - lastBatch >= 0.5, nextToken < words.count {
                    test.reply.appendChunk(words[nextToken], to: 0)
                    nextToken += 1
                    lastBatch = now
                }
                return
            }
            if !ready {
                if summaryTime == nil {
                    // The preceding vsync can be far from the actual presentation-layer
                    // read on a loaded device. Normalize motion using the sampling clock.
                    let before = CACurrentMediaTime()
                    let lines = visibleLines(in: scroll, window: window, includeExiting: true)
                    recordMotion(lines, scroll: scroll, time: before)
                    if test.profile == .interrupt { recordTouch(in: scroll, lines: previousLines) }
                    report.probeMS = max(report.probeMS, 1000 * (CACurrentMediaTime() - before))
                }
                if let summaryTime {
                    guard now - summaryTime >= 0.7 else { return }
                    _ = visibleLines(in: scroll, window: window)
                    ready = true
                    test.status = "Drag"
                    lastBatch = now
                } else if test.profile != .interrupt, elapsed >= 4.5, report.tokens == test.profile.tokenCount(at: 4) {
                    // Measure the settled tail before adding the separate visual sample.
                    previousLines.removeAll()
                    report.bottomGap = abs(scroll.contentSize.height + scroll.adjustedContentInset.bottom - scroll.bounds.maxY)
                    test.reply.appendChunk("\n\n" + ChatFollowStressProfile.examples, to: 0)
                    summaryTime = now
                } else if now - lastBatch >= test.profile.batchInterval || (test.profile != .interrupt && elapsed >= 4) {
                    let target = test.profile.tokenCount(at: elapsed)
                    let tokens = ChatFollowStressProfile.tokens
                    var chunk = ""
                    for i in report.tokens..<target { chunk += tokens[i % tokens.count] }
                    if !chunk.isEmpty {
                        let before = CACurrentMediaTime()
                        test.reply.appendChunk(chunk, to: 0)
                        report.appendMS = max(report.appendMS, 1000 * (CACurrentMediaTime() - before))
                        report.maxBatch = max(report.maxBatch, target - report.tokens)
                        report.tokens = target
                        report.batches += 1
                    }
                    lastBatch = now
                }
                return
            }
            if dragging, !scroll.isTracking, !scroll.isDecelerating, !scroll.isDragging {
                let lines = visibleLines(in: scroll, window: window)
                if let readingStart {
                    for (id, point) in lines {
                        guard let anchor = readingLines[id] else { continue }
                        report.readingChecks += 1
                        report.readingDrift = max(report.readingDrift, abs(point.y - anchor.y))
                    }
                    if now - readingStart >= 1.6 {
                        report.readingGrowth = scroll.contentSize.height - readingHeight
                        complete()
                        return
                    }
                } else {
                    readingLines = lines
                    readingHeight = scroll.contentSize.height
                    readingStart = now
                }
            }
            if now - lastBatch >= 0.18 {
                test.reply.appendChunk("\n\nThe next area is $x^2$.", to: 0)
                lastBatch = now
            }
        }

        // A fast stream can move a full line between the previous display-link
        // sample and touch-down. Record both references on the same line.
        private final class ContactObserver: UIGestureRecognizer {
            weak var monitor: Monitor?

            override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
                defer { state = .failed }
                guard let monitor else { return }
                monitor.contactAnchor = nil
                monitor.report.contactChecks = 0
                guard let scroll = monitor.scroll, let window = scroll.window,
                      let anchor = monitor.handoffAnchor,
                      let point = monitor.visibleLines(in: scroll, window: window)[anchor.line] else { return }
                monitor.contactAnchor = (anchor.line, point.y)
                monitor.report.beforeTouch = anchor.y - point.y
                monitor.report.contactJump = 0
            }
        }

        private func recordTouch(in scroll: UIScrollView, lines: [Line: CGPoint]) {
            guard let presented = scroll.layer.presentation()?.bounds.minY else { return }
            if !scroll.isTracking, !dragging {
                if trackingTouch { travelAtTap = report.travel }
                trackingTouch = false
                if let travelAtTap { report.afterTap = report.travel - travelAtTap }
                // Freeze the center line at touch-down. The scroll view can already
                // have transferred its animated position by the time the pan begins.
                let center = scroll.convert(scroll.bounds, to: scroll.window).midY
                guard let anchor = lines.min(by: { abs($0.value.y - center) < abs($1.value.y - center) }) else { return }
                handoffAnchor = (anchor.key, anchor.value.y)
                report.handoffLag = scroll.contentOffset.y - presented + contentShift
                report.handoffJump = 0
            } else {
                trackingTouch = true
                guard let anchor = handoffAnchor, let point = lines[anchor.line] else { return }
                report.handoffJump = max(report.handoffJump, anchor.y - point.y)
                if let contactAnchor, let current = lines[contactAnchor.line] {
                    report.contactChecks += 1
                    report.contactJump = max(report.contactJump, contactAnchor.y - current.y)
                }
                if dragging { report.handoffFrames += 1 }
            }
        }

        private func complete() {
            link?.invalidate()
            let data = try? JSONEncoder().encode(report)
            test.status = data.map { String(decoding: $0, as: UTF8.self) } ?? "Encoding failed"
            test.finish()
        }

        private struct Report: Encodable {
            var textWidth: CGFloat = 0
            var tokens = 0, batches = 0, frames = 0, movingFrames = 0, lineChecks = 0, readingChecks = 0
            var visibleMath = 0, maxBatch = 0, ticks = 0
            var handoffFrames = 0, handoffLag: CGFloat = 0, handoffJump: CGFloat = 0
            var contactChecks = 0, beforeTouch: CGFloat = 0, contactJump: CGFloat = 0
            var afterTap: CGFloat = 0
            var probeMS = 0.0, appendMS = 0.0
            var peakLag: CGFloat = 0, viewportAnimations = 0
            var travel: CGFloat = 0, reverse: CGFloat = 0, stepAt60Hz: CGFloat = 0, frameMS = 0.0
            var relativeShift: CGFloat = 0, horizontalShift: CGFloat = 0, bottomGap: CGFloat = 0
            var readingDrift: CGFloat = 0, readingGrowth: CGFloat = 0
        }

        private func recordMotion(_ lines: [Line: CGPoint], scroll: UIScrollView, time: TimeInterval) {
            let viewport = scroll.convert(scroll.bounds.inset(by: scroll.adjustedContentInset), to: scroll.window)
            report.ticks += 1
            defer {
                previousLines = lines.filter { viewport.contains($0.value) }
                previousTime = time
            }
            guard previousTime > 0 else { return }
            let dt = time - previousTime
            report.frameMS = max(report.frameMS, dt * 1000)
            var deltas: [CGFloat] = []
            for (id, point) in lines {
                guard let last = previousLines[id] else { continue }
                deltas.append(last.y - point.y)
                report.horizontalShift = max(report.horizontalShift, abs(last.x - point.x))
            }
            guard let low = deltas.min(), let high = deltas.max() else { return }
            report.frames += 1
            report.lineChecks += deltas.count
            report.relativeShift = max(report.relativeShift, high - low)
            report.reverse = max(report.reverse, -low)
            // Record the largest step at the equivalent of 60 Hz even on a busy simulator.
            report.stepAt60Hz = max(report.stepAt60Hz, high / max(1, dt * 60))
            report.travel += low
            if low > 0.1 { report.movingFrames += 1 }
        }

        private struct Line: Hashable {
            // Hold the view for the comparison frame so an address cannot be recycled.
            let view: ChatMarkdownTextView
            let fragment: Int
            let range: NSRange
        }

        private func visibleLines(in scroll: UIScrollView, window: UIWindow, includeExiting: Bool = false) -> [Line: CGPoint] {
            guard let screen = window.layer.presentation() else { return [:] }
            let viewport = scroll.convert(scroll.bounds.inset(by: scroll.adjustedContentInset), to: window)
            // Avoid materializing presentation layers or TextKit fragments for the full
            // history. Allow extra room for a moving layer while the model is already pinned.
            let presentedY = scroll.layer.presentation()?.bounds.minY ?? scroll.bounds.minY
            let offset = presentedY - scroll.bounds.minY - contentShift
            if includeExiting {
                report.peakLag = max(report.peakLag, abs(offset))
                if scroll.layer.animationKeys()?.contains(where: { $0.hasPrefix("chat.streaming.follow.") }) == true {
                    report.viewportAnimations += 1
                }
            }
            let nearViewport = viewport.offsetBy(dx: 0, dy: offset).insetBy(dx: 0, dy: -viewport.height * 2)
            // A burst can carry all previously visible lines beyond the top. Track their
            // exit for this one frame if TextKit still has a live layout for the same range.
            let tracked = includeExiting ? Set(previousLines.keys.map(\.view)) : []
            var result: [Line: CGPoint] = [:]
            var attachments = 0
            func visit(_ view: UIView) {
                guard !view.isHidden else { return }
                guard let paragraph = view as? ChatMarkdownParagraphView else {
                    for child in view.subviews { visit(child) }
                    return
                }
                if historyLayer == nil {
                    var host: UIView = paragraph
                    while let parent = host.superview, parent !== scroll { host = parent }
                    if host.superview === scroll { historyLayer = host.layer }
                }
                let text = paragraph.textView
                let wasVisible = tracked.contains(text)
                guard wasVisible || paragraph.convert(paragraph.bounds, to: window).intersects(nearViewport),
                      text.window === window, let layer = text.layer.presentation(), !layer.bounds.isEmpty else { return }
                // The scroll offset alone misses animation of the SwiftUI content layer.
                let origin = layer.convert(CGPoint.zero, to: screen)
                guard wasVisible || CGRect(origin: origin, size: layer.bounds.size).intersects(viewport),
                      let layout = text.textLayoutManager else { return }
                report.textWidth = max(report.textWidth, layer.bounds.width)
                if summaryTime != nil, !ready {
                    let storage = text.textStorage
                    storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
                        if let math = value as? ChatMathAttachment, math.image != nil { attachments += 1 }
                    }
                }
                var index = 0
                layout.enumerateTextLayoutFragments(from: nil, options: []) { fragment in
                    let frame = fragment.layoutFragmentFrame
                    for line in fragment.textLineFragments where line.characterRange.length > 0 {
                        let point = CGPoint(x: origin.x + frame.minX + line.typographicBounds.minX,
                                            y: origin.y + frame.minY + line.typographicBounds.minY)
                        let id = Line(view: text, fragment: index, range: line.characterRange)
                        if viewport.contains(point) || (wasVisible && previousLines[id] != nil) { result[id] = point }
                    }
                    index += 1
                    return true
                }
            }
            visit(scroll)
            report.visibleMath = max(report.visibleMath, attachments)
            return result
        }

        private func chatScroll(in view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView, !(scroll is UITextView),
               scroll.bounds.height > 300, scroll.contentSize.height > scroll.bounds.height {
                return scroll
            }
            for child in view.subviews {
                if let match = chatScroll(in: child) { return match }
            }
            return nil
        }
    }
}
#endif
