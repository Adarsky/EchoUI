import SwiftUI
import SwiftData
import UIKit


// MARK: - Chat view
struct ChatView: View {
    let bot: Bot
    let botID: UUID
    let currentBotModel: BotModel?
    let isPreviewSeeded: Bool

    @State var messages: [ChatMessageModel] = []
    @State var selectedMessageIDs: Set<UUID>?
    @State var showCharacterProfile = false
    @State var inputText: String = ""
    @State var attachmentDraft = ChatAttachmentDraft()
    @State var compactSheet: ChatCompactSheet?
    @State var currentHistory: ChatHistory?
    @State var jump: ChatJump?
    @State var pendingDestination: StoryDestination?
    @State var replySession: ChatReplySession?
    @State var completedResponseCount = 0

    var isGenerating: Bool { replySession?.isRunning == true }
    var isThinking: Bool { replySession?.isThinking == true }
    @State var hasRestoredDraft = false
    @State var hasLoadedInitialHistory = false
    @State var isLoadingHistory = false
    @State var historyLoadFailed = false
    @State var historyLoadTask: Task<Void, Never>?
    @State var historyLoadID: UUID?

    @State var toasts = ChatToasts()
    @State var showMissingAPIAlert = false
    @State var openSettings = false
    @State var showPersonaPickerForNewChat = false
    @State var choosingInitialStory = false
    @State var didOfferInitialStory = false
    @State var chatPersonaID: UUID?
    @State var hasChatPersonaOverride = false

    @Environment(\.colorScheme) var colorScheme
    @Environment(\.scenePhase) var scenePhase
    @Environment(\.modelContext) var modelContext
    @EnvironmentObject var apiManager: APIManager
    @Environment(PersonaManager.self) var personaManager
    @Environment(PrivateChatAccess.self) var privateChatAccess: PrivateChatAccess?
    @Query var chatFolders: [ChatFolder]
    @Query(sort: [SortDescriptor(\PersonaModel.name)]) var personas: [PersonaModel]
    @AppStorage(ChatAppearanceStorageKeys.appearanceRevision) var chatAppearanceRevision = 0
    @AppStorage(ChatSystemPrompt.markdownInstructionsKey) private var includeMarkdownInstructions = false
    @AppStorage(ChatStreamingStorageKeys.chunkFlushIntervalMs) var streamChunkFlushIntervalMs = ChatStreamingDefaults.chunkFlushIntervalMs
    @State var activeChatAppearance = ChatAppearanceSnapshot.defaultValue
    @State private var readingAreas = ChatReadingAreas()
    @State private var profileButtonWidth: CGFloat = 196

    init(bot: BotModel, prepared: PreparedChat? = nil) {
        self.bot = bot.asBot()
        self.botID = bot.id
        self.currentBotModel = bot
        self.isPreviewSeeded = false
        if let prepared, prepared.botID == bot.id {
            _messages = State(initialValue: prepared.messages)
            _replySession = State(initialValue: prepared.replySession)
            _currentHistory = State(initialValue: prepared.history)
            _jump = State(initialValue: prepared.jump)
            _chatPersonaID = State(initialValue: prepared.personaID)
            _hasChatPersonaOverride = State(initialValue: prepared.hasPersonaOverride)
            _activeChatAppearance = State(initialValue: prepared.appearance)
            _hasLoadedInitialHistory = State(initialValue: true)
        }
    }

    init(bot: Bot, previewMessages: [ChatMessageModel]) {
        self.bot = bot
        self.botID = bot.id
        self.currentBotModel = nil
        self.isPreviewSeeded = true
        self._messages = State(initialValue: previewMessages)
    }

    var currentSystemPrompt: String {
        ChatSystemPrompt.make(
            persona: currentPersona?.systemPrompt,
            character: currentBotModel?.subtitle ?? bot.subtitle,
            includeMarkdownInstructions: includeMarkdownInstructions,
            scenario: currentHistory?.scenarioPrompt
        )
    }

    var initialMessages: [ChatMessageModel] {
        ChatMessageModel.initialMessages(greeting: bot.greeting)
    }

    var currentPersona: PersonaModel? {
        if hasChatPersonaOverride {
            guard let chatPersonaID else { return nil }
            return personas.first { $0.id == chatPersonaID }
        }

        return globalPersona
    }

    var globalPersona: PersonaModel? {
        personaManager.activePersona(from: personas)
    }

    var canAccessCurrentChat: Bool {
        PrivateChatVisibility.canAccess(botID: botID, folders: chatFolders,
                                        isUnlocked: privateChatAccess?.isUnlocked == true)
    }

    var body: some View {
        Group {
            if canAccessCurrentChat {
                chatContent
            } else {
                ContentUnavailableView("Private Chat Locked", systemImage: "lock",
                                       description: Text("Unlock the Private folder to open this conversation."))
            }
        }
        .onChange(of: canAccessCurrentChat) { _, allowed in
            guard !allowed else { return }
            cancelHistoryLoading()
            if isGenerating { stopGeneration() }
            selectedMessageIDs = nil
            compactSheet = nil
            attachmentDraft.clear()
            toasts.clear()
            messages = []
            currentHistory = nil
            hasLoadedInitialHistory = false
        }
    }

    var attachmentDestination: ChatAttachmentDraft.Destination? {
        guard !isPreviewSeeded, let server = apiManager.selectedServer else { return nil }
        let model = CharacterGenerationSettings.resolvedModel(for: currentBotModel, server: server)
        return .init(model: .init(server: server, modelID: model), scope: server.attachmentScope)
    }

    private var chatContent: some View {
        ZStack {
            chatBackground

            ChatSnowfall()
                .ignoresSafeArea(.keyboard)

            messagesScrollView
        }
        .overlay(alignment: .top) {
            if replySession?.isCompacting == true {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Compacting context…").font(.subheadline)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glassEffect(.regular, in: .capsule)
                .padding(.top, 8)
                .allowsHitTesting(false)
            }
        }
        .chatNotifications(toasts, obscured: attachmentDraft.menuSource != nil)
        .overlay {
            if let source = attachmentDraft.menuSource {
                ChatAttachmentMenuOverlay(draft: attachmentDraft, source: source)
            }
        }
        .modifier(AttachmentPickers(draft: attachmentDraft, toasts: toasts))
        .sheet(item: $compactSheet) { sheet in
            NavigationStack {
                ChatCompactionView(history: sheet.history, messages: messages, systemPrompt: currentSystemPrompt,
                                   focus: sheet.focus)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { compactSheet = nil }
                        }
                    }
            }
            .environmentObject(apiManager)
        }
        .environment(\.chatAppearance, activeChatAppearance)
        .environment(\.chatReadingAreas, activeChatAppearance.needsReadingMask ? readingAreas : nil)
        .environment(\.bot, bot)
        .environment(\.isGenerating, isGenerating)
        .environment(\.showCursor, true)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        // Reserve room for Back, New Chat and the system margins. Otherwise
        // a long name pushes the profile photo into the overflow menu on SE.
        .onGeometryChange(for: CGFloat.self) { proxy in
            min(220, max(96, proxy.size.width - 180))
        } action: { width in
            profileButtonWidth = width
        }
        .toolbar {
            if selectedMessageIDs == nil {
                ChatHeaderBar(bot: currentBotModel?.asBot() ?? bot, isGenerating: isGenerating,
                              showCharacterProfile: $showCharacterProfile, maxWidth: profileButtonWidth)
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New Chat", systemImage: "square.and.pencil") {
                        startNewChatTapped()
                    }
                    .disabled(isLoadingHistory)
                }
            }
        }
        .onAppear {
            if !hasLoadedInitialHistory {
                ChatAppearanceStore.migrateLegacyWallpaperIfNeeded()
            }
            refreshActiveAppearance()
            if !hasLoadedInitialHistory && !isLoadingHistory && !historyLoadFailed && !isPreviewSeeded {
                hasLoadedInitialHistory = true
                loadHistory()
            }
            restoreDraftIfNeeded()
            offerFirstStoryIfNeeded()
        }
        .task(id: attachmentDestination) {
            // Share the selected model's first lookup with the profile before it opens.
            guard let target = attachmentDestination, let server = apiManager.selectedServer else {
                attachmentDraft.configure(for: nil, support: .none)
                return
            }
            let initial = apiManager.modelCapabilities.cached(target.model)?.attachments ?? .none
            attachmentDraft.configure(for: target, support: initial)
            let loaded = await apiManager.modelCapabilities.load(target.model) { try APIModelCatalogRequest.saved(server) }
            guard !Task.isCancelled, target == attachmentDestination else { return }
            attachmentDraft.configure(for: target, support: loaded?.attachments ?? initial)
        }
        .onChange(of: showCharacterProfile) { _, shown in
            if shown { attachmentDraft.showsMenu = false }
        }
        .onChange(of: chatAppearanceRevision) { _, _ in
            refreshActiveAppearance()
        }
        .onChange(of: currentChatAppearanceID) { _, _ in
            refreshActiveAppearance()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                persistDraftImmediately()
                saveChatHistory()
            }
        }
        .onDisappear {
            selectedMessageIDs = nil
            persistDraftImmediately()
            guard !showCharacterProfile else { return }
            cancelHistoryLoading()
            // The session owns the request while this view is off screen.
        }
        .onChange(of: replySession?.outcome) { _, outcome in
            guard let outcome else { return }
            if outcome == .completed { completedResponseCount += 1 }
            if outcome == .saveFailed {
                toasts.show(.error("Couldn’t save chat", message: "Please try again before leaving this chat."))
            }
            if outcome == .stopped, let replySession { messages = replySession.messages }
            replySession = nil
        }
        .disabled(isLoadingHistory || historyLoadFailed)
        .overlay {
            if isLoadingHistory { ChatLoadingIndicator().id(historyLoadID) }
            if historyLoadFailed {
                ContentUnavailableView {
                    Label("Couldn’t Load Chat", systemImage: "exclamationmark.triangle")
                } description: {
                    Text("Your saved conversation has not been changed.")
                } actions: {
                    Button("Try Again") { loadHistory() }
                }
                .background(.background)
            }
        }
        .sheet(isPresented: $openSettings) {
            APIManagerView(selectedServer: $apiManager.selectedServer)
                .environmentObject(apiManager)
        }
        .sheet(isPresented: $showPersonaPickerForNewChat) {
            if let scenarios = currentBotModel?.scenarios, !scenarios.isEmpty {
                NewStoryPicker(scenarios: scenarios, defaultGreeting: bot.greeting, personas: personas,
                               globalPersona: globalPersona, start: beginStory)
            } else {
                NavigationStack {
                    List {
                        Section("Choose persona for new chat") {
                            ForEach(personas) { persona in
                                Button {
                                    showPersonaPickerForNewChat = false
                                    performStartNewChat(persona: persona, hasPersonaOverride: true)
                                } label: {
                                    HStack(spacing: 12) {
                                        PersonaAvatar(persona, size: 32)

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(persona.name)
                                                .foregroundStyle(.primary)
                                            Text(persona.systemPrompt)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }

                                        Spacer()

                                        if currentPersona?.id == persona.id {
                                            Image(systemName: "checkmark.circle.fill")
                                                .foregroundStyle(.blue)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .navigationTitle("New Chat Persona")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") {
                                showPersonaPickerForNewChat = false
                            }
                        }
                    }
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
        .alert("No API server selected", isPresented: $showMissingAPIAlert) {
            Button("Settings") { openSettings = true }
            Button("OK", role: .cancel) { }
        } message: {
            Text("Please select or configure an API endpoint to continue.")
        }
        .navigationDestination(isPresented: $showCharacterProfile) {
            ChatBotProfileView(
                bot: bot,
                botModel: currentBotModel,
                botID: botID,
                chatAppearanceID: currentChatAppearanceID,
                currentChatTokenCount: currentChatTokenCount,
                contextHistory: currentHistory,
                contextMessages: messages,
                contextSystemPrompt: currentSystemPrompt,
                personas: personas,
                currentPersona: currentPersona,
                globalPersona: globalPersona,
                hasPersonaOverride: hasChatPersonaOverride,
                onOpenBookmark: openBookmark,
                activeHistoryID: currentHistory?.persistentModelID,
                onViewHistory: {
                    if isGenerating { cancelGeneration() }
                    saveChatHistory()
                },
                onSelectHistory: {
                    guard saveChatHistory() else { return }
                    loadSelectedHistory($0)
                    showCharacterProfile = false
                },
                onDeleteHistory: { [activeID = currentHistory?.persistentModelID] deletedID in
                    if deletedID == activeID { resetDeletedHistory() }
                },
                onSelectPersona: setActiveChatPersona,
                onUseGlobalPersona: clearChatPersonaOverride
            )
            .environmentObject(apiManager)
        }
    }
}
