import SwiftUI

struct ThinkingReasoningStep: View {
    let block: ChatMarkdownBlock
    let isFirst: Bool
    let isLast: Bool
    let isStreaming: Bool
    let isNew: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.chatMarkdownFades) private var fadesStreamingText
    @ScaledMetric(relativeTo: .body) private var dotDiameter = 7.0
    @ScaledMetric(relativeTo: .body) private var firstLineCenter = 10.0
    @ScaledMetric(relativeTo: .body) private var stepSpacing = 14.0
    @State private var hasAppeared = false

    var body: some View {
        ChatMarkdownBlockView(block: block)
            .equatable()
            .environment(\.chatMarkdownFades, (hasAppeared || isNew) && fadesStreamingText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, dotDiameter + 10)
            .padding(.bottom, isLast ? 0 : stepSpacing)
            .background(alignment: .leading) {
                rail
                    .frame(width: dotDiameter)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .onAppear {
                guard !hasAppeared else { return }
                withAnimation(isNew && isStreaming && !reduceMotion ? .easeOut(duration: 0.32) : nil) {
                    hasAppeared = true
                }
            }
    }

    private var rail: some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            let contentHeight = height - (isLast ? 0 : stepSpacing)
            let center = min(firstLineCenter, max(0, contentHeight / 2))
            let dotTop = center - dotDiameter / 2
            let dotBottom = center + dotDiameter / 2
            let visible = hasAppeared || !isNew || !isStreaming || reduceMotion
            let lineColor = Color.secondary.opacity(0.55)

            ZStack(alignment: .top) {
                if !isFirst {
                    Rectangle()
                        .fill(lineColor)
                        .frame(width: 1.5, height: max(0, dotTop))
                }
                if !isLast {
                    Rectangle()
                        .fill(lineColor)
                        .frame(width: 1.5, height: visible ? max(0, height - dotBottom) : 0)
                        .offset(y: dotBottom)
                }
                Circle()
                    .fill(.secondary)
                    .frame(width: dotDiameter, height: dotDiameter)
                    .scaleEffect(visible ? 1 : 0.15)
                    .opacity(visible ? 1 : 0)
                    .offset(y: dotTop)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}
