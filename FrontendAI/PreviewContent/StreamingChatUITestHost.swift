#if DEBUG
import SwiftUI

/// Reproducible production chat, with a local stream instead of a configured API.
struct StreamingChatUITestHost: View {
    @State private var selectedMessageIDs: Set<UUID>?
    @State private var messages = initialMessages()
    @State private var inputText = ProcessInfo.processInfo.arguments.contains("--chat-long-draft")
        ? "Tell me a long story about something.\nUse Markdown and several chapters.\nInclude a surprising ending.\nMake the characters memorable.\nContinue with more details."
        : "Show me streaming Markdown."
    @State private var generating = false
    @State private var streamTask: Task<Void, Never>?
    @State private var completedResponseCount = 0
    @State private var showsSendDetails = false
    @Environment(\.dynamicTypeSize) private var systemDynamicTypeSize

    private var usesManualSteps: Bool {
        ProcessInfo.processInfo.arguments.contains("--chat-controls-ui-testing")
    }

    private static func initialMessages() -> [ChatMessageModel] {
        if ProcessInfo.processInfo.arguments.contains("--chat-reply-in-history") {
            let earlierMessages = (1...16).map { index in
                ChatMessageModel(content: "Earlier message \(index).", isUser: true)
            }
            let shortReply = "The concise answer."
            let expandedReply = """
                The expanded answer.

                The first option is to take the trail along the river.

                The second option is to follow the road past the forest.
                """
            let laterMessages = (1...6).map { index in
                ChatMessageModel(content: "Follow-up \(index).\n\nTell me more about the route.", isUser: true)
            }
            return earlierMessages + [
                ChatMessageModel(content: "Which route should I take?", isUser: true),
                ChatMessageModel(content: shortReply, isUser: false, variants: [shortReply, expandedReply])
            ] + laterMessages
        }
        if ProcessInfo.processInfo.arguments.contains("--chat-tall-reply") {
            let longReply = "# Long response begins here\n\n" + (1...80).map {
                "Paragraph \($0). The traveler followed the river through the forest, listening to the wind and looking for the road home."
            }.joined(separator: "\n\n") + "\n\nEnd of the long response."
            return [
                ChatMessageModel(content: "Welcome to the chat.", isUser: false, isGreeting: true),
                ChatMessageModel(content: "Tell me a story.", isUser: true),
                ChatMessageModel(content: longReply, isUser: false, variants: [longReply, "A short alternative response."])
            ]
        }
        if ProcessInfo.processInfo.arguments.contains("--chat-greeting") {
            return [ChatMessageModel(content: "Welcome to the chat.", isUser: false, isGreeting: true)]
        }
        if ProcessInfo.processInfo.arguments.contains("--chat-long-history") {
            return (1...24).map { index in
                ChatMessageModel(content: "History message \(index).\n\nThis is a longer conversation. Scroll away from the latest reply to read earlier messages.", isUser: false)
            }
        }
        if ProcessInfo.processInfo.arguments.contains("--chat-controls-ui-testing") { return [] }
        return [ChatMessageModel(content: "Send a message to preview streaming Markdown.", isUser: false)]
    }

    var body: some View {
        NavigationStack {
            ChatScreenView(
                model: ChatScreenModel(
                    messages: messages, botName: "Preview", appearance: .defaultValue,
                    composer: .init(isGenerating: generating, isThinking: false,
                                    sendButtonStyle: .defaultValue, placeholder: "Message"),
                    completedResponseCount: completedResponseCount
                ),
                bindings: ChatScreenBindings(inputText: $inputText, selectedMessageIDs: $selectedMessageIDs),
                actions: ChatScreenActions(
                    messages: .init(regenerate: regenerate, switchVariant: { id, offset in
                        messages.first(where: { $0.id == id })?.switchVariant(offset: offset)
                    }, edit: { _ in },
                                    delete: { ids in
                                        messages.removeAll { ids.contains($0.id) }
                                        return true
                                    }, branch: { _ in }),
                    composer: .init(send: send, stop: stop)
                )
            )
            .environment(\.chatSendAnimationEnabled, !ProcessInfo.processInfo.arguments.contains("--chat-disable-send-animation"))
            .dynamicTypeSize(ProcessInfo.processInfo.arguments.contains("--chat-accessibility-text") ? .accessibility3 : systemDynamicTypeSize)
            .safeAreaInset(edge: .top) {
                if usesManualSteps {
                    HStack {
                        Button("Think") { messages.last?.appendChunk("<think>Checking the details.", to: messages.last?.currentIndex ?? 0) }
                            .accessibilityIdentifier("streaming.think")
                        Button("Reply") {
                            guard let message = messages.last else { return }
                            let prefix = message.isThinkingInProgress ? "</think>" : ""
                            message.appendChunk(prefix + "A formatted **reply** is arriving.", to: message.currentIndex)
                        }
                            .accessibilityIdentifier("streaming.reply")
                        if ProcessInfo.processInfo.arguments.contains("--typing-indicator-ui-testing") {
                            Menu("Chunk") {
                                Button("Whitespace") {
                                    messages.last?.appendChunk(" \n\t", to: messages.last?.currentIndex ?? 0)
                                }
                                .accessibilityIdentifier("streaming.whitespace")
                                Button("End thinking") {
                                    messages.last?.appendChunk("</think>", to: messages.last?.currentIndex ?? 0)
                                }
                                .accessibilityIdentifier("streaming.end-thinking")
                            }
                            .accessibilityIdentifier("streaming.chunk")
                        }
                        Button("Fail") {
                            messages.last?.setFailure(.classified(message: "Request rejected by the API (HTTP 402)."))
                            stop()
                        }
                        .accessibilityIdentifier("streaming.fail")
                        Button("Finish", action: finish)
                            .accessibilityIdentifier("streaming.finish")
                    }
                    .buttonStyle(.bordered)
                    .disabled(!generating)
                }
            }
            .navigationTitle("Streaming preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                Button("Send sample", action: send).disabled(generating)
                    .accessibilityIdentifier("streaming.send")
            }
            .toolbar {
                if ProcessInfo.processInfo.arguments.contains("--chat-header-avatar") {
                    ToolbarItem(placement: .principal) {
                        ChatHeaderBar(bot: BotKey.defaultValue, isGenerating: generating,
                                      showCharacterProfile: .constant(false))
                    }
                }
            }
            .navigationDestination(isPresented: $showsSendDetails) {
                Text("The chat remains available after leaving during a send.")
                    .navigationTitle("Send details")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .task {
            if ProcessInfo.processInfo.arguments.contains("--autoplay-streaming") {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                send()
            }
        }
        .onDisappear { streamTask?.cancel() }
    }

    private func send() {
        guard !generating, !inputText.isEmpty else { return }
        guard !ProcessInfo.processInfo.arguments.contains("--chat-reject-send") else { return }
        messages.append(ChatMessageModel(content: inputText, isUser: true, animatesSend: true))
        inputText = ""
        let reply = ChatMessageModel(content: "", isUser: false)
        reply.setStreaming(true)
        messages.append(reply)
        generating = true
        if ProcessInfo.processInfo.arguments.contains("--chat-navigate-during-send") {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(80))
                showsSendDetails = true
            }
        }
        guard !usesManualSteps else { return }
        streamTask = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            reply.appendChunk("<think>Preparing a formatted reply.", to: 0)
            do { try await Task.sleep(for: .milliseconds(700)) } catch { return }
            reply.appendChunk("</think>", to: 0)
            let chunks = [
                "# Live Markdown\n\n", "Normal text ", "arrives with ", "a soft fade. ",
                "*Italic ", "is already ", "gray and slanted", "*. ",
                "***Bold italic ", "keeps the same ", "gray styling", "***.\n\n",
                "## More formatting\n\n", "**Bold ", "appears immediately", "**, and ",
                "~~strikethrough ", "does too", "~~. ", "`inline code", "` stays monospace.\n\n",
                "Visit [the site](https://example.com)", " with ", "*italic text ", "beside a link", "*.\n\n",
                "```swift\n", "let message = ", "\"Hello\"\n", "print(message)\n", "```\n\n",
                "All done."
            ]
            for chunk in chunks {
                do { try await Task.sleep(for: .milliseconds(160)) } catch { return }
                reply.appendChunk(chunk, to: 0)
            }
            do { try await Task.sleep(for: .milliseconds(600)) } catch { return }
            finish()
        }
    }

    private func stop() {
        streamTask?.cancel()
        if let reply = messages.last {
            reply.finalizeThinkingNow()
            reply.setStreaming(false)
            _ = reply.discardEmptyCurrentVariant()
            if reply.isDiscardableEmptyAssistantPlaceholder {
                messages.removeAll { $0.id == reply.id }
            }
        }
        generating = false
    }

    private func finish() {
        messages.last?.finalizeThinkingNow()
        if messages.last?.finishStreaming() == true { completedResponseCount += 1 }
        generating = false
    }

    private func regenerate(_ message: ChatMessageModel) {
        guard !generating else { return }
        message.addNewVariant()
        message.setStreaming(true)
        generating = true
    }
}
#endif
