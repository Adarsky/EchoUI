import SwiftData
import SwiftUI

struct ChatBotProfileView: View {
    let bot: Bot
    let botModel: BotModel?
    let botID: UUID
    let chatAppearanceID: String?
    var currentChatTokenCount = 0
    var contextHistory: ChatHistory?
    var contextMessages: [ChatMessageModel] = []
    var contextSystemPrompt = ""
    var personas: [PersonaModel] = []
    var currentPersona: PersonaModel?
    var globalPersona: PersonaModel?
    var hasPersonaOverride = false
    var onOpenBookmark: (StoryDestination) -> Void = { _ in }
    var activeHistoryID: PersistentIdentifier?
    var onViewHistory: () -> Void = { }
    var onSelectHistory: ((ChatHistory) -> Void)? = nil
    var onDeleteHistory: ((PersistentIdentifier) -> Void)? = nil
    var onSelectPersona: (PersonaModel?) -> Void = { _ in }
    var onUseGlobalPersona: () -> Void = { }

    @EnvironmentObject private var apiManager: APIManager
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var loadedKey: ModelCapabilitiesStore.Key?
    @State private var capabilities = ModelCapabilities()
    @State private var showThinkingEffort = false
    @State private var draftThinkingEffort = APIThinkingEffort.defaultValue
    @State private var showHistory = false
    @State private var avatarScroll = CharacterAvatarScroll()
    @State private var hasShownTokens = false
    @State private var editingMoment: ChatMoment?
    @State private var showSettingsSaveError = false
    @State private var settingsSaveErrorMessage = ""

    var body: some View {
        List {
            Section {
                CharacterAvatarSpace(
                    name: bot.name,
                    motion: avatarScroll,
                    hasPhoto: botModel.map { $0.avatarData != nil } ?? (bot.avatarData != nil)
                )
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            Section {
                currentChatTokenSection
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            ProfileLibrary(botID: botID, activeID: activeHistoryID, open: onOpenBookmark) { editingMoment = $0 }
            Section("Character Persona") {
                personaPickerSection
            }
            Section {
                if let selectedServer {
                    CharacterAPIRow(icon: apiIcon, title: Text(selectedServer.name), detail: endpointHostText) {
                        statusPill
                    }
                    currentAPIModelRow
                    if loadedKey != modelKey {
                        LabeledContent("Thinking Effort") { ProgressView() }
                    } else if loadedKey != nil, capabilities.efforts.count > 1 {
                        currentAPIThinkingEffortRow
                    }
                } else {
                    Label("Select an API server to configure this character.", systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Current API")
            } footer: {
                if selectedServer != nil {
                    Text("Changes apply only to this character.")
                }
            }
            Section("Chat settings") {
                if let history = contextHistory {
                    NavigationLink {
                        ChatCompactionView(history: history, messages: contextMessages,
                                           systemPrompt: contextSystemPrompt)
                    } label: {
                        Label("Compact Context", systemImage: "arrow.down.right.and.arrow.up.left")
                    }
                    .accessibilityIdentifier("character.compact")
                }
                NavigationLink {
                    ChatAppearanceSettingsView(
                        botID: botID,
                        botName: bot.name,
                        chatID: chatAppearanceID
                    )
                } label: {
                    Label("Chat Appearance", systemImage: "paintpalette")
                }
            }
        }
        .sheet(item: $editingMoment) { MomentEditor(moment: $0) }
        .scrollIndicators(showThinkingEffort ? .hidden : .visible)
        .background(Color(.systemGroupedBackground))
        .modifier(CharacterAvatarHeader(bot: bot, model: botModel, motion: avatarScroll))
        .allowsHitTesting(!showThinkingEffort)
        .accessibilityHidden(showThinkingEffort)
        .overlayPreferenceValue(ThinkingEffortAnchorKey.self) { anchor in
            GeometryReader { geometry in
                if showThinkingEffort {
                    ThinkingEffortOverlay(
                        selection: $draftThinkingEffort,
                        efforts: capabilities.efforts,
                        sourceY: anchor.map { geometry[$0].midY } ?? geometry.size.height / 2
                    ) {
                        setThinkingEffortPresented(false)
                    }
                    .transition(.opacity)
                }
            }
        }
        .task(id: modelKey) {
            await loadCapabilities()
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("History", systemImage: "clock.arrow.circlepath") {
                    onViewHistory()
                    showHistory = true
                }
                .disabled(showThinkingEffort)
            }
        }
        .navigationDestination(isPresented: $showHistory) {
            ChatHistoryListView(
                botID: botID, botName: bot.name, onSelectHistory: onSelectHistory, onDeleteHistory: onDeleteHistory
            )
        }
        .onDisappear {
            if showThinkingEffort {
                commitThinkingEffortIfNeeded()
            }
        }
        .alert("Could Not Save Character Settings", isPresented: $showSettingsSaveError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(settingsSaveErrorMessage)
        }
    }

    private var currentChatTokenSection: some View {
        CurrentTokenUsageBadge(
            usedTokens: currentChatTokenCount,
            contextLength: loadedKey == modelKey ? capabilities.contextLength : nil,
            rollOnAppear: !hasShownTokens
        )
        .onAppear { hasShownTokens = true }
        .accessibilityIdentifier("character.token-usage")
    }

    @ViewBuilder
    private var currentAPIModelRow: some View {
        if let selectedServer {
            NavigationLink {
                CharacterModelPickerView(
                    selectedModelOverride: modelOverrideBinding,
                    server: selectedServer,
                    catalog: apiManager.characterModelCatalog
                )
            } label: {
                CharacterAPIRow(icon: Image(systemName: "cpu"), title: Text("Model"), detail: effectiveModelName) {
                    EmptyView()
                }
            }
            .buttonStyle(.plain)
            .disabled(botModel == nil)
            .accessibilityIdentifier("character.api-model")
        }
    }

    private var currentAPIThinkingEffortRow: some View {
        ThinkingEffortPicker(selection: selectedThinkingEffort) {
            setThinkingEffortPresented(true)
        }
        .disabled(botModel == nil)
        .anchorPreference(key: ThinkingEffortAnchorKey.self, value: .bounds) { $0 }
    }

    private func setThinkingEffortPresented(_ isPresented: Bool) {
        guard isPresented != showThinkingEffort else { return }
        if isPresented {
            draftThinkingEffort = selectedThinkingEffort
        }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) {
            showThinkingEffort = isPresented
        }
        if !isPresented {
            commitThinkingEffortIfNeeded()
        }
    }

    private func commitThinkingEffortIfNeeded() {
        guard let botModel, let selectedServer, loadedKey == modelKey,
              capabilities.efforts.contains(draftThinkingEffort),
              draftThinkingEffort != selectedThinkingEffort else { return }
        CharacterGenerationSettings.setThinkingEffortOverride(
            draftThinkingEffort,
            for: botModel,
            server: selectedServer
        )
        saveCharacterSettings()
    }

    private var personaPickerSection: some View {
        CharacterPersonaPicker(
            personas: personas,
            currentPersona: currentPersona,
            globalPersona: globalPersona,
            hasPersonaOverride: hasPersonaOverride,
            onSelectPersona: onSelectPersona,
            onUseGlobalPersona: onUseGlobalPersona
        )
    }

    private var statusPill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)

            Text(selectedServer?.connectionStatus.displayName ?? "Offline")
                .font(.caption.bold())
                .foregroundStyle(statusColor)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(statusColor.opacity(0.12), in: Capsule())
    }

    private var selectedServer: APIServer? {
        apiManager.selectedServer
    }

    private var modelOverrideBinding: Binding<String?> {
        Binding(
            get: {
                guard let selectedServer else { return nil }
                return CharacterGenerationSettings.modelOverride(
                    for: botModel,
                    server: selectedServer
                )
            },
            set: { newValue in
                guard let botModel, let selectedServer else { return }
                CharacterGenerationSettings.setModelOverride(
                    newValue,
                    for: botModel,
                    server: selectedServer
                )
                saveCharacterSettings()
            }
        )
    }

    private var selectedThinkingEffort: APIThinkingEffort {
        guard let selectedServer else { return .defaultValue }
        return CharacterGenerationSettings.resolvedThinkingEffort(
            for: botModel,
            botID: botID,
            server: selectedServer,
            capabilities: capabilities
        )
    }

    private var modelKey: ModelCapabilitiesStore.Key? {
        guard let selectedServer else { return nil }
        let model = CharacterGenerationSettings.resolvedModel(for: botModel, server: selectedServer)
        return model.isEmpty ? nil : .init(server: selectedServer, modelID: model)
    }

    private var effectiveModelName: String {
        modelKey?.modelID ?? "No model selected"
    }

    private func loadCapabilities() async {
        if loadedKey != modelKey { showThinkingEffort = false }
        guard let key = modelKey, let selectedServer else {
            loadedKey = nil
            capabilities = ModelCapabilities()
            return
        }
        let result = await apiManager.modelCapabilities.load(key) {
            try APIModelCatalogRequest.saved(selectedServer)
        }
        guard !Task.isCancelled, key == modelKey else { return }
        capabilities = result ?? key.fallback
        loadedKey = key
    }

    private var endpointHostText: String {
        guard let selectedServer else { return "Select a server in chat settings" }
        let provider = selectedServer.type.displayName
        guard let host = normalizedAPIHost else { return provider }
        return selectedServer.name.caseInsensitiveCompare(provider) == .orderedSame ? host : "\(provider) · \(host)"
    }

    private var apiIcon: Image {
        let host = normalizedAPIHost ?? ""
        switch selectedServer?.type {
        case .openai where host == "api.openai.com":
            return Image(.aiCompanyOpenAI)
        case .openrouter where host == "openrouter.ai" || host.hasSuffix(".openrouter.ai"):
            return Image(.aiCompanyOpenRouter)
        default:
            return Image(systemName: "server.rack")
        }
    }

    private var normalizedAPIHost: String? {
        guard let selectedServer else { return nil }
        let normalizedBaseURL = selectedServer.type.normalizedBaseURL(selectedServer.baseURL)
        return URL(string: normalizedBaseURL)?.host?.lowercased()
    }

    private var statusColor: Color {
        switch selectedServer?.connectionStatus {
        case .online:
            return .green
        case .warning:
            return .orange
        case .offline, .none:
            return .red
        }
    }

    private func saveCharacterSettings() {
        do {
            try modelContext.save()
        } catch {
            settingsSaveErrorMessage = error.localizedDescription
            showSettingsSaveError = true
        }
    }
}

#Preview {
    let botID = UUID()
    let bot = Bot(
        id: botID,
        name: "Luna",
        avatarSystemName: "livephoto",
        iconColor: .purple,
        subtitle: "You are a dreamy assistant.\\nUse a warm, poetic voice.",
        date: "Today",
        isPinned: false,
        greeting: "Hi! I'm Luna.\\nLet's explore the stars together. ✨",
        avatarData: nil
    )
    let botModel = BotModel(
        id: botID,
        name: bot.name,
        subtitle: bot.subtitle,
        date: bot.date,
        avatarSystemName: bot.avatarSystemName,
        iconColorName: "purple",
        isPinned: false,
        greeting: bot.greeting
    )
    let apiManager = APIManager()
    apiManager.selectedServer = APIServer(
        name: "OpenRouter",
        baseURL: "https://openrouter.ai",
        selectedModel: "openai/gpt-4o-mini",
        availableModels: ["openai/gpt-4o-mini", "anthropic/claude-sonnet-4"],
        type: .openrouter,
        connectionStatus: .online
    )

    return NavigationStack {
        ChatBotProfileView(
            bot: bot,
            botModel: botModel,
            botID: botID,
            chatAppearanceID: nil
        )
    }
    .environmentObject(apiManager)
    .modelContainer(for: BotModel.self, inMemory: true)
}
