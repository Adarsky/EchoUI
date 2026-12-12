import SwiftUI
import SwiftData
import UIKit


// MARK: - Chat view
struct ChatView: View {
    let bot: Bot
    let botID: UUID
    let currentBotModel: BotModel?
    let isPreviewSeeded: Bool

    let maxContextMessages = 300

    @State var messages: [ChatMessageModel] = []
    @State var selectedMessageIDs: Set<UUID>?
    @State var showCharacterProfile = false
    @State var inputText: String = ""
    @State var currentHistory: ChatHistory?
    @State var isManualHistoryLoad = false
    @State var streamingReply: ChatMessageModel?
    @State var isGenerating = false
    @State var isThinking = false
    @State var completedResponseCount = 0
    @State var generationTask: Task<Void, Never>? = nil
    @State var activeGenerationID: UUID?
    @State var hasRestoredDraft = false
    @State var hasLoadedInitialHistory = false
    @State var isLoadingHistory = false
    @State var historyLoadFailed = false
    @State var historyLoadTask: Task<Void, Never>?
    @State var historyLoadID: UUID?

    @State var notification: ChatNotification?
    @State var showMissingAPIAlert = false
    @State var openSettings = false
    @State var showPersonaPickerForNewChat = false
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
    @State var hasPositionedInitialMessages = false
    @State var isPositioningInitialMessages = false

    init(bot: BotModel, prepared: PreparedChat? = nil) {
        self.bot = bot.asBot()
        self.botID = bot.id
        self.currentBotModel = bot
        self.isPreviewSeeded = false
        if let prepared, prepared.botID == bot.id {
            _messages = State(initialValue: prepared.messages)
            _currentHistory = State(initialValue: prepared.history)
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
            character: bot.subtitle,
            includeMarkdownInstructions: includeMarkdownInstructions
        )
    }

    var currentGreeting: String {
        CharacterTextFormatting.normalized(bot.greeting)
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
            messages = []
            currentHistory = nil
            hasLoadedInitialHistory = false
            isManualHistoryLoad = false
        }
    }

    private var chatContent: some View {
        ZStack {
            chatBackground

            messagesScrollView
        }
        .chatNotifications($notification)
        .environment(\.chatAppearance, activeChatAppearance)
        .environment(\.bot, bot)
        .environment(\.isGenerating, isGenerating)
        .environment(\.showCursor, true)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            if selectedMessageIDs == nil {
                ToolbarItem(placement: .principal) {
                    navigationHeaderBar
                }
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
            if !hasLoadedInitialHistory && !isLoadingHistory && !isManualHistoryLoad && !isPreviewSeeded {
                hasLoadedInitialHistory = true
                loadHistory()
            }
            restoreDraftIfNeeded()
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
            if isGenerating {
                stopGeneration()
            }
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
            NavigationStack {
                List {
                    Section("Choose persona for new chat") {
                        ForEach(personas) { persona in
                            Button {
                                showPersonaPickerForNewChat = false
                                performStartNewChat(persona: persona, hasPersonaOverride: true)
                            } label: {
                                HStack(spacing: 12) {
                                    persona.avatarImage
                                        .resizable()
                                        .frame(width: 32, height: 32)
                                        .clipShape(Circle())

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
                tokenWindow: currentTokenWindow,
                personas: personas,
                currentPersona: currentPersona,
                globalPersona: globalPersona,
                hasPersonaOverride: hasChatPersonaOverride,
                onViewHistory: {
                    if isGenerating { stopGeneration() }
                    saveChatHistory()
                },
                onSelectHistory: {
                    guard saveChatHistory() else { return }
                    loadSelectedHistory($0)
                    showCharacterProfile = false
                },
                onSelectPersona: setActiveChatPersona,
                onUseGlobalPersona: clearChatPersonaOverride
            )
            .environmentObject(apiManager)
        }
    }
}
