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
    @State private var stressStatus = "Send sample"
    @Environment(\.dynamicTypeSize) private var systemDynamicTypeSize

    private let stressProfile = ChatFollowStressProfile.requested
    private let appearance: ChatAppearanceSnapshot = {
        var snapshot = ChatAppearanceSnapshot.defaultValue
        guard let width = ProcessInfo.processInfo.environment["CHAT_TEST_WIDTH"] else { return snapshot }
        let full = width == "full"
        let percent = full ? 100 : Double(width) ?? 82
        snapshot.userMessageBubbleWidthRatio = percent / 100
        snapshot.botMessageBubbleWidthRatio = percent / 100
        snapshot.userMessageFullWidth = full
        snapshot.botMessageFullWidth = full
        return snapshot
    }()

    private var usesManualSteps: Bool {
        ProcessInfo.processInfo.arguments.contains("--chat-controls-ui-testing")
    }

    private static func initialMessages() -> [ChatMessageModel] {
        if ProcessInfo.processInfo.arguments.contains("--chat-table-math-preview") {
            let answer = #"""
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
                """#
            return [ChatMessageModel(content: answer, isUser: false)]
        }
        if ProcessInfo.processInfo.arguments.contains("--chat-wide-math-preview") {
            let sum = (1...24).map { "x_{\($0)}" }.joined(separator: " + ")
            let answer = """
                Add the components of the vector.

                The sum $\(sum)$ gives the total.

                Here is the full expression.

                $$\(sum)$$

                All 24 terms are included.
                """
            return [ChatMessageModel(content: answer, isUser: false)]
        }
        if ProcessInfo.processInfo.arguments.contains("--chat-math-preview") {
            let series = #"""
                **Series** · Adding the first $n$ positive integers gives a triangular number.

                \[\sum_{k=1}^{n} k = \frac{n(n+1)}{2}\]
                """#
            return [
                ChatMessageModel(content: "Can you give me a few examples from math class?", isUser: true),
                ChatMessageModel(content: ChatFollowStressProfile.examples + "\n\n" + series, isUser: false)
            ]
        }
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
        let showsHeader = ProcessInfo.processInfo.arguments.contains("--chat-header-avatar")
        NavigationStack {
            ChatScreenView(
                model: ChatScreenModel(
                    messages: messages, botName: "Preview", appearance: appearance,
                    composer: .init(isGenerating: generating, isThinking: false, placeholder: "Message"),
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
            .overlay {
                if let stressProfile, generating, let reply = messages.last {
                    ChatFollowStressProbe(profile: stressProfile, reply: reply, status: $stressStatus, finish: finish)
                        .frame(width: 1, height: 1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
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
            .navigationTitle(showsHeader ? "" : "Streaming preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                Button("Send sample", action: send).disabled(generating)
                    .accessibilityLabel(stressStatus)
                    .accessibilityIdentifier("streaming.send")
            }
            .toolbar {
                if showsHeader {
                    ChatHeaderBar(bot: BotKey.defaultValue, isGenerating: generating,
                                  showCharacterProfile: .constant(false))
                }
            }
            .navigationDestination(isPresented: $showsSendDetails) {
                Text("The chat remains available after leaving during a send.")
                    .navigationTitle("Send details")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        // Honor the UI tests' dark fixture even when the simulator is in light mode.
        .preferredColorScheme(UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark" ? .dark : nil)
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
        guard !usesManualSteps, stressProfile == nil else { return }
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
        let reply = messages.last
        reply?.stopStreaming(in: &messages)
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
