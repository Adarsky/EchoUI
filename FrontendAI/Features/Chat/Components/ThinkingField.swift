import SwiftUI
import UIKit

struct ThinkingField: View {
    @ObservedObject var msg: ChatMessageModel
    @State private var isSheetPresented = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ThinkingStatusTimeline(startedAt: msg.isThinkingInProgress ? msg.streamingStartedAt : nil) { phrase in
            let status = phrase ?? (msg.isStreaming || msg.thinkingDurationText != nil ? msg.thinkingStatusText : "Thinking complete")
            Button {
                isSheetPresented = true
            } label: {
                HStack(spacing: 6) {
                    Text(status)
                        .font(.footnote.weight(.semibold))
                        .contentTransition(.opacity)

                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .accessibilityHidden(true)
                }
                .foregroundStyle(.secondary)
            }
            .accessibilityLabel(status)
            .accessibilityHint("Shows this reply’s reasoning")
            .accessibilityInputLabels([status, "Show reasoning"])
            .accessibilityIdentifier("chat.thinking")
        }
        .buttonStyle(.glass)
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .smooth(duration: 0.28), value: msg.isThinkingInProgress)
        .onChange(of: msg.currentIndex) { _, _ in
            isSheetPresented = false
        }
        .sheet(isPresented: $isSheetPresented) {
            ThinkingReasoningSheet(
                msg: msg
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }
}

private struct ThinkingReasoningSheet: View {
    let msg: ChatMessageModel
    @State private var isFullScreen = false
    @State private var sheetPosition = ScrollPosition(edge: .top)
    @State private var fullScreenPosition = ScrollPosition(edge: .top)

    var body: some View {
        ZStack {
            if !isFullScreen {
                ThinkingReasoningReader(msg: msg, isFullScreen: false, position: $sheetPosition) { offset in
                    fullScreenPosition.scrollTo(y: offset)
                    isFullScreen = true
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .fullScreenCover(isPresented: $isFullScreen) {
            ThinkingReasoningReader(msg: msg, isFullScreen: true, position: $fullScreenPosition) { offset in
                sheetPosition.scrollTo(y: offset)
                isFullScreen = false
            }
        }
    }
}

private struct ThinkingReasoningReader: View {
    @ObservedObject var msg: ChatMessageModel
    let isFullScreen: Bool
    @Binding var position: ScrollPosition
    let changePresentation: (CGFloat) -> Void
    @Environment(\.chatAppearance) private var chatAppearance
    @State private var readingOffset: CGFloat = 0

    private var titleText: String {
        guard let thinkingDurationText = msg.thinkingDurationText else { return "Thinking complete" }
        return "Thought for \(thinkingDurationText)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Group {
                    if msg.isStreaming && msg.isThinkingInProgress {
                        ThinkingStatusTimeline(startedAt: msg.streamingStartedAt) { phrase in
                            ThinkingShimmerTitle(text: phrase ?? "Thinking")
                        }
                    } else {
                        Text(titleText)
                    }
                }
                .font(.title3.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    changePresentation(readingOffset)
                } label: {
                    Label(
                        isFullScreen ? "Return to sheet" : "Open full screen",
                        systemImage: isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
                    )
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                }
                .buttonBorderShape(.circle)
                .buttonStyle(.glass)
                .accessibilityIdentifier(isFullScreen ? "chat.thinking.collapse" : "chat.thinking.expand")
            }
            ScrollView(.vertical, showsIndicators: true) {
                ThinkingReasoningTimeline(
                    blocks: msg.thinkingMarkdownBlocks,
                    isStreaming: msg.isStreaming && msg.isThinkingInProgress,
                    fadesStreamingText: chatAppearance.messageTextFadeInEnabled
                )
            }
            .scrollPosition($position)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                max(0, geometry.contentOffset.y + geometry.contentInsets.top)
            } action: { _, offset in
                readingOffset = offset
            }
            .background {
                if msg.isThinkingInProgress, let start = msg.streamingStartedAt {
                    ThinkingASCIIBackground(startedAt: start)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 20)
        .padding(.top, 20)
    }
}

private struct ThinkingShimmerTitle: View {
    let text: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        if reduceMotion || scenePhase != .active {
            Text(text)
        } else {
            Text(text).phaseAnimator([0.65, 1.0]) { title, opacity in
                title.opacity(opacity)
            } animation: { _ in
                .easeInOut(duration: 0.85)
            }
        }
    }
}

private struct ThinkingFieldPreviewHost: View {
    @StateObject private var message: ChatMessageModel

    init(message: ChatMessageModel) {
        _message = StateObject(wrappedValue: message)
    }

    var body: some View {
        ThinkingField(msg: message)
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.systemBackground))
    }
}

#Preview("Thinking In Progress") {
    let message = ChatMessageModel(content: "", isUser: false)
    message.setStreaming(true)
    message.appendChunk("<think>Checking the details before answering.", to: 0)
    return ThinkingFieldPreviewHost(message: message)
}

#Preview("Thinking Completed") {
    ThinkingFieldPreviewHost(
        message: ChatMessageModel(
            content: "<think>Collected relevant context, then drafted a concise result.</think>Here is the final assistant message.",
            isUser: false
        )
    )
}
