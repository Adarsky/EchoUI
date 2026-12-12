import SwiftUI

struct ChatChunkTimeRow: View {
    let appearance: ChatAppearanceSnapshot

    @AppStorage(ChatStreamingStorageKeys.chunkFlushIntervalMs) private var interval = ChatStreamingDefaults.chunkFlushIntervalMs
    @State private var showsSheet = false

    var body: some View {
        Button {
            showsSheet = true
        } label: {
            LabeledContent("Chunk Time") {
                Text("\(Int(ChatStreamingDefaults.clampedChunkFlushIntervalMs(interval).rounded())) ms")
                    .monospacedDigit()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("appearance.chunkTime")
        .sheet(isPresented: $showsSheet) {
            NavigationStack {
                ChunkTimeSheet(interval: $interval, appearance: appearance)
            }
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
        }
    }
}

private struct ChunkTimeSheet: View {
    @Binding var interval: Double
    let appearance: ChatAppearanceSnapshot

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                VStack(spacing: 0) {
                    Slider(
                        value: $interval,
                        in: ChatStreamingDefaults.minChunkFlushIntervalMs...ChatStreamingDefaults.maxChunkFlushIntervalMs,
                        step: 10
                    )
                    .accessibilityLabel("Chunk time")
                    .accessibilityValue("\(Int(interval.rounded())) milliseconds")

                    HStack {
                        Text("\(Int(ChatStreamingDefaults.minChunkFlushIntervalMs)) ms")
                        Spacer()
                        Text("\(Int(ChatStreamingDefaults.maxChunkFlushIntervalMs)) ms")
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                }
                .padding(.vertical, 4)
            } header: {
                Text("Chunk time: \(Int(interval.rounded())) ms")
                    .textCase(nil)
                    .monospacedDigit()
                    .accessibilityIdentifier("appearance.chunkTime.header")
            } footer: {
                Text("Shorter intervals show smaller pieces of a reply more often. This applies to every chat.")
            }

            Section("Live Preview") {
                ChunkTimePreview(interval: interval, appearance: appearance)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            }
        }
        .navigationTitle("Chunk Time")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Reset") {
                    interval = ChatStreamingDefaults.chunkFlushIntervalMs
                }
                .disabled(interval == ChatStreamingDefaults.chunkFlushIntervalMs)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .onAppear {
            interval = ChatStreamingDefaults.clampedChunkFlushIntervalMs(interval)
        }
    }
}

private struct ChunkTimePreview: View {
    let interval: Double
    let appearance: ChatAppearanceSnapshot

    @StateObject private var message = ChatMessageModel(content: "", isUser: false)
    @State private var availableWidth: CGFloat = 300

    private let sample = "The bookshop is still quiet. Behind the counter, a brass bell catches the morning light."

    var body: some View {
        ChatAppearancePreviewRow(text: sample, isUser: false, availableWidth: availableWidth)
            .hidden()
            .overlay(alignment: .topLeading) {
                if message.content.isEmpty {
                    TypingIndicator()
                        .padding(appearance.usesFullWidthLayout(isUser: false) ? .vertical : .all, ChatMessageBubble.contentInset)
                } else {
                    ChatMessageBubble(message: message)
                        .font(.footnote)
                        .frame(maxWidth: max(1, availableWidth * appearance.clampedBotMessageBubbleWidthRatio), alignment: .leading)
                }
            }
            .environment(\.chatAppearance, appearance)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Example reply")
            .accessibilityValue(message.content)
            .accessibilityIdentifier("appearance.chunkTime.preview")
            .task(id: interval) { await playSample() }
    }

    private func playSample() async {
        message.setStreaming(false)
        message.replaceCurrentVariant(with: "")
        message.setStreaming(true)

        // Simulate a steady source so moving the slider changes only the display cadence.
        let flushMs = Int(ChatStreamingDefaults.clampedChunkFlushIntervalMs(interval).rounded())
        let sourceCharacterMs = 30
        var elapsedMs = 0
        var index = sample.startIndex
        while index < sample.endIndex {
            try? await Task.sleep(for: .milliseconds(flushMs))
            guard !Task.isCancelled else { return }
            elapsedMs += flushMs
            let count = min(elapsedMs / sourceCharacterMs, sample.count)
            let nextIndex = sample.index(sample.startIndex, offsetBy: count)
            if index < nextIndex {
                message.appendChunk(String(sample[index..<nextIndex]), to: 0)
                index = nextIndex
            }
        }
        message.finishStreaming()
    }
}
