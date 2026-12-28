import SwiftUI
import SwiftData

struct ChatCompactSheet: Identifiable {
    let id = UUID()
    let history: ChatHistory
    let focus: String
}

struct ChatCompactionView: View {
    let history: ChatHistory
    let messages: [ChatMessageModel]
    let systemPrompt: String
    @EnvironmentObject private var api: APIManager
    @State private var focus: String
    @State private var rebuild: Bool
    private struct Request {
        let id = UUID()
        let plan: ChatCompactionPlan
        let memory: ChatContextMemory
        let chatModel: String
        let tokens: Int
        let focus: String
    }
    @State private var request: Request?
    @State private var failure: String?
    @State private var showReset = false
    @State private var expanded = false
    @State private var before: Int?

    init(history: ChatHistory, messages: [ChatMessageModel], systemPrompt: String, focus: String = "") {
        self.history = history
        self.messages = messages
        self.systemPrompt = systemPrompt
        _focus = State(initialValue: focus)
        _rebuild = State(initialValue: !focus.isEmpty && history.contextMemory?.checkpoint != nil)
    }

    var body: some View {
        List {
            if let server = api.selectedServer {
                let memory = history.contextMemory ?? ChatContextMemory(scope: server.attachmentScope)
                if memory.scope == server.attachmentScope {
                    controls(server, memory: memory)
                } else {
                    Section {
                        Label("This context belongs to a different API.", systemImage: "lock")
                        resetButton
                    } footer: {
                        Text("Switch back to use the saved context, or reset it to start here. Original messages stay in this story.")
                    }
                }
            } else {
                ContentUnavailableView("No API selected", systemImage: "server.rack",
                                       description: Text("Choose an API server in Settings."))
            }
        }
        .navigationTitle("Compact Context")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .task(id: request?.id) {
            guard let request else { return }
            await run(request)
        }
        .onDisappear { request = nil }
        .onChange(of: api.selectedServer?.attachmentScope) { _, _ in request = nil }
        .alert("Reset context?", isPresented: $showReset) {
            Button("Reset", role: .destructive) {
                guard let server = api.selectedServer else { return }
                save(ChatContextMemory(scope: server.attachmentScope))
                before = nil
                rebuild = false
                expanded = false
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Remove the summary, pinned excerpts and auto-compact settings. Your messages and bookmarks stay in the story.")
        }
        .alert("Couldn’t compact context", isPresented: Binding(
            get: { failure != nil }, set: { if !$0 { failure = nil } }
        )) {
            Button("OK") { failure = nil }
        } message: { Text(failure ?? "") }
    }

    private func run(_ job: Request) async {
        defer { if request?.id == job.id { request = nil } }
        do {
            _ = try await api.compact(job.plan, history: history, messages: messages,
                                      memory: job.memory, chatModel: job.chatModel, focus: job.focus)
            guard !Task.isCancelled, request?.id == job.id else { return }
            before = job.tokens
            expanded = true
            rebuild = false
            focus = ""
        } catch {
            guard !Task.isCancelled, request?.id == job.id else { return }
            failure = (error as? ChatCompactionError)?.localizedDescription
                ?? ChatReplyStreamService.userFacingFailure(from: error).message
        }
    }

    @ViewBuilder private func controls(_ server: APIServer, memory: ChatContextMemory) -> some View {
        let model = CharacterGenerationSettings.resolvedModel(for: history.bot, server: server)
        let length = api.modelCapabilities.forGeneration(.init(server: server, modelID: model)).contextLength
        let payload = ChatConversationContext.payload(messages: messages, systemPrompt: systemPrompt,
                                                       memory: memory, contextLength: length)
        let tokens = ChatConversationContext.tokenEstimate(payload)
        let plan = ChatCompactionPlan.make(messages: messages, memory: memory, contextLength: length,
                                           systemPrompt: systemPrompt, rebuild: rebuild)
        let busy = request != nil
        let replying = api.replySessions.session(for: history.botID, historyID: history.persistentModelID) != nil
        Section {
            CurrentTokenUsageBadge(usedTokens: tokens, contextLength: length)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
        } footer: {
            if let before, before > tokens {
                Label("\(before.formatted()) → \(tokens.formatted()) estimated tokens", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .accessibilityIdentifier("compact.savings")
            } else {
                Text("Only the context sent to the model changes. All messages stay in this story.")
            }
        }

        Section {
            NavigationLink {
                CharacterModelPickerView(selectedModelOverride: binding(\.modelOverride, memory: memory),
                                         server: server, catalog: api.characterModelCatalog, compactChatModel: model)
            } label: {
                Label {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Summary model")
                        Text(memory.modelOverride ?? "Same as chat · \(model)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                } icon: { Image(systemName: "cpu") }
            }
            .accessibilityIdentifier("compact.model")
            Toggle(isOn: binding(\.automatic, memory: memory)) {
                Label("Auto-compact", systemImage: "arrow.triangle.2.circlepath")
            }
            .accessibilityIdentifier("compact.automatic")
        } footer: {
            Text("Auto-compact runs at about \(Int(Double(length ?? ChatCompactionPlan.defaultWindow) * ChatCompactionPlan.automaticFraction).formatted()) estimated tokens or \(ChatConversationContext.historyLimit) uncompressed messages. Summaries use extra requests to \(server.name) and may cost money.")
            if length == nil {
                Text("The model hasn’t reported its context size. Using an estimated \(ChatCompactionPlan.defaultWindow.formatted())-token window.")
            }
        }
        .disabled(busy || replying)

        Section {
            if memory.checkpoint != nil {
                Toggle(isOn: $rebuild) {
                    Label("Rebuild from originals", systemImage: "arrow.counterclockwise")
                }
                .disabled(busy || replying)
                .accessibilityIdentifier("compact.rebuild")
            }
            if let plan {
                TextField("Details to keep (optional)", text: $focus, axis: .vertical)
                    .lineLimit(1...4)
                    .disabled(busy || replying)
                    .accessibilityIdentifier("compact.focus")
                Button {
                    request = busy ? nil : Request(plan: plan, memory: memory, chatModel: model,
                                                   tokens: tokens, focus: focus)
                } label: {
                    HStack(spacing: 12) {
                        if busy { ProgressView().controlSize(.small) }
                        else { Image(systemName: "arrow.down.right.and.arrow.up.left") }
                        Text(busy ? "Cancel compaction" : "Compact now")
                            .fontWeight(.medium)
                    }
                }
                .disabled(replying || model.isEmpty)
                .accessibilityIdentifier("compact.now")
                .tint(busy ? .red : .blue)
            } else {
                Label(memory.checkpoint == nil ? "More conversation needed" : "Context is up to date",
                      systemImage: memory.checkpoint == nil ? "bubble.left.and.bubble.right" : "checkmark.circle")
                    .foregroundStyle(.secondary)
            }
        } footer: {
            if replying {
                Text("Wait for the current reply to finish.")
            } else if let plan {
                if rebuild {
                    Text("Reread the original text instead of the previous summary. Your pinned messages stay pinned.")
                }
                Text("Keep the last \(plan.recentCount) messages in full. Summarize older text without sending photos or files. Long stories may take several requests.")
            } else {
                Text("The latest exchange always stays in full. You can also type /compact in the chat.")
            }
        }

        if let checkpoint = memory.validCheckpoint(in: messages[...]) {
            Section {
                DisclosureGroup(isExpanded: $expanded) {
                    Text(verbatim: checkpoint.text)
                        .font(.callout)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("compact.text")
                } label: {
                    Label("Summary", systemImage: "text.alignleft")
                }
                .accessibilityIdentifier("compact.summary")
                NavigationLink {
                    ChatOriginalsView(lines: ChatArchiveLine.lines(messages.prefix(checkpoint.through)),
                                      pinBudget: ChatContextRecall.pinBudget(contextLength: length),
                                      pinned: binding(\.pinned, memory: memory))
                } label: {
                    Label("Original messages", systemImage: "text.magnifyingglass")
                        .badge(memory.pinned.count)
                }
                .accessibilityIdentifier("compact.originals")
                resetButton
            } header: {
                Text("Through message #\(checkpoint.through)")
            } footer: {
                Text("Summarized by \(checkpoint.model). Related excerpts are found locally. Pin originals to keep the exact wording in context.")
            }
            .disabled(busy || replying)
        }
    }

    private var resetButton: some View {
        Button("Reset context", role: .destructive) { showReset = true }
            .accessibilityIdentifier("compact.reset")
    }

    private func binding<Value>(_ key: WritableKeyPath<ChatContextMemory, Value>,
                                memory: ChatContextMemory) -> Binding<Value> {
        Binding {
            (history.contextMemory ?? memory)[keyPath: key]
        } set: { value in
            var updated = history.contextMemory ?? memory
            guard updated.scope == api.selectedServer?.attachmentScope else { return }
            updated[keyPath: key] = value
            save(updated)
        }
    }

    private func save(_ memory: ChatContextMemory) {
        do { try history.saveContextMemory(memory) }
        catch { failure = error.localizedDescription }
    }
}
