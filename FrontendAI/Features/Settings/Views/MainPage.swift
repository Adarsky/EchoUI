import SwiftUI
import Foundation
import SwiftData
import UIKit

struct MainPage: View {
    @State private var showSheetSettings = false
    @State private var chatNavigationPath: [MainPageRoute] = []
    @State private var openingBotID: UUID?
    @State private var openingDestination: StoryDestination?
    @State private var showsStorySearch = false
    @State private var editingMoment: ChatMoment?
    @State private var searchSelection: StoryDestination?
    @State private var chatHistoryCache = ChatHistoryCache()
    @State private var showsChatOpenError = false
    @State private var botForFolderAssignment: BotModel?
    @State private var draftsByBotID: [UUID: String] = [:]
    @State private var isArchiveRevealed = false
    @State private var archivePull = ChatArchivePullState()
    @State private var showsArchiveError = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion


    @State private var botToDelete: BotModel? = nil
    @State private var showDeleteAlert = false
    @State private var chatUpdateError: String?
    @State private var checkingAPIStatusServerUUID: UUID? = nil
    @State private var checkingAPIStatusRequestUUID: UUID? = nil
    @AppStorage("showMainHubAPIStatus") private var legacyShowMainHubAPIStatus = true
    @AppStorage("mainPageAPIStatusDisplayStyle") private var apiStatusDisplayStyleRawValue = MainPageAPIStatusDisplayStyle.coloredDot.rawValue
    @AppStorage("mainPageAPIStatusDisplayStyleDidMigrate") private var didMigrateAPIStatusDisplayStyle = false

    @AppStorage("chatFoldersEnabled") private var chatFoldersEnabled = true
    @AppStorage("showSavedMoments") private var showSavedMoments = true
    @AppStorage("selectedChatFolderID") private var selectedChatFolderID = ChatFolder.allFolderID
    @State private var folderNavigationDirection = 1
    @State private var privateChatAccess = PrivateChatAccess()
    @Environment(\.scenePhase) private var scenePhase
    @State private var privateFolderAuthenticationMessage = "Face ID is required to open the Private folder."
    @State private var showsPrivateFolderAuthenticationAlert = false

    @Query var bots: [BotModel]
    @Query private var chatHistories: [ChatHistory]
    @Query(sort: [SortDescriptor(\ChatFolder.sortIndex), SortDescriptor(\ChatFolder.name)]) private var chatFolders: [ChatFolder]
    @Environment(\.modelContext) var modelContext
    
    @EnvironmentObject var apiManager: APIManager
    @Query var servers: [APIServer]
    
    private var activeServerName: String {
        apiManager.selectedServer?.name ?? "No API"
    }
    
    private var displayedServerName: String {
        guard activeServerName.count > 12 else { return activeServerName }
        return String(activeServerName.prefix(12)) + "…"
    }
    
    private var apiConnectionStatus: APIConnectionStatus {
        apiManager.selectedServer?.connectionStatus ?? .offline
    }

    private var apiStatusDisplayStyle: MainPageAPIStatusDisplayStyle {
        MainPageAPIStatusDisplayStyle(rawValue: apiStatusDisplayStyleRawValue) ?? .coloredDot
    }

    private var isWaitingForAPIStatusResponse: Bool {
        guard let selectedServerUUID = apiManager.selectedServer?.uuid else { return false }
        return checkingAPIStatusServerUUID == selectedServerUUID && checkingAPIStatusRequestUUID != nil
    }
    
    private var apiStatusLabel: some View {
        HomeAPIStatusLabel(
            style: apiStatusDisplayStyle,
            serverName: displayedServerName,
            status: apiConnectionStatus,
            isChecking: isWaitingForAPIStatusResponse
        )
        .accessibilityIdentifier("home.apiStatus")
    }

    private var selectedChatFolder: ChatFolder? {
        guard chatFoldersEnabled else { return nil }
        guard selectedChatFolderID != ChatFolder.allFolderID else { return nil }
        return chatFolders.first { $0.id.uuidString == selectedChatFolderID }
    }

    private var visibleBots: [BotModel] {
        PrivateChatVisibility.visibleBots(
            from: activeBots,
            folders: chatFolders,
            foldersEnabled: chatFoldersEnabled,
            selectedFolderID: selectedChatFolderID,
            unlockedPrivateFolderID: privateChatAccess.isUnlocked ? selectedChatFolderID : nil
        )
    }

    private var activeBots: [BotModel] {
        bots.filter { !$0.isArchived }
    }

    private var searchableIDs: Set<UUID> {
        if selectedChatFolder?.isPrivate == true {
            guard privateChatAccess.isUnlocked else { return [] }
            return Set(bots.filter { selectedChatFolder?.contains(botID: $0.id) == true }.map(\.id))
        }
        return Set(PrivateChatVisibility.visibleBots(from: bots, folders: chatFolders, foldersEnabled: false,
                                                    selectedFolderID: ChatFolder.allFolderID,
                                                    unlockedPrivateFolderID: nil).map(\.id))
    }

    private var archiveScope: ChatArchiveScope {
        if let folder = selectedChatFolder, folder.isPrivate {
            return .privateFolder(folder.id)
        }
        return .regular
    }

    private var canShowArchive: Bool {
        selectedChatFolder?.isPrivate != true || privateChatAccess.isUnlocked
    }

    private var folderSignature: String {
        chatFolders.map { $0.id.uuidString }.joined(separator: "|")
    }

    private var chatFolderListTransition: AnyTransition {
        let insertionEdge: Edge = folderNavigationDirection >= 0 ? .trailing : .leading
        let removalEdge: Edge = folderNavigationDirection >= 0 ? .leading : .trailing
        return .asymmetric(
            insertion: .move(edge: insertionEdge).combined(with: .opacity),
            removal: .move(edge: removalEdge).combined(with: .opacity)
        )
    }

    var body: some View {
        NavigationStack(path: $chatNavigationPath) {
            chatList
                .navigationTitle("Echo UI")
                .toolbar {
                    if apiStatusDisplayStyle != .hidden {
                        ToolbarItem(placement: .largeSubtitle) {
                            apiStatusLabel.frame(maxWidth: .infinity, alignment: .leading)
                        }
                        ToolbarItem(placement: .subtitle) { apiStatusLabel }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        if !bots.isEmpty {
                            Button("Search Stories", systemImage: "magnifyingglass") { showsStorySearch = true }
                                .accessibilityIdentifier("home.search")
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu("Main Menu", systemImage: "line.3.horizontal") {
                            Button("Settings", systemImage: "gearshape", action: openSettings)
                            Button("Personas", systemImage: "person.2", action: openPersonas)
                            Button("Archived Chats", systemImage: "archivebox", action: openArchive)
                                .disabled(!canShowArchive)
                                .accessibilityIdentifier("home.archive.open")
                            Button("New Character", systemImage: "plus", action: createCharacter)
                        }
                        .labelStyle(.iconOnly)
                    }
                }
                .navigationDestination(for: MainPageRoute.self) { route in
                    MainPageDestinationView(route: route, bots: bots, openChat: openChat)
                }
        }
        .overlay(alignment: .top) {
            ChatArchivePullIndicator(pull: $archivePull)
                .allowsHitTesting(false)
        }
        .overlay {
            if let openingBotID {
                ChatLoadingIndicator()
                    .task { await prepareChat(openingBotID) }
                    .id(openingBotID)
            }
        }
        .alert("Couldn’t Load Chat", isPresented: $showsChatOpenError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your saved conversation has not been changed. Tap the chat to try again.")
        }
        .sheet(isPresented: $showSheetSettings) {
            SettingsSheetView(
                isPresented: $showSheetSettings,
                apiStatusDisplayStyle: $apiStatusDisplayStyleRawValue
            )
        }
        .sheet(item: $botForFolderAssignment) { bot in
            ChatFolderAssignmentSheet(bot: bot)
        }
        .sheet(item: $editingMoment) { moment in
            if canAccess(moment.history.botID) { MomentEditor(moment: moment) }
        }
        .sheet(isPresented: $showsStorySearch, onDismiss: {
            if let searchSelection, searchableIDs.contains(searchSelection.botID) {
                openStory(searchSelection)
            }
            searchSelection = nil
        }) {
            StorySearchView(allowed: searchableIDs, isPrivate: selectedChatFolder?.isPrivate == true) { item in
                searchSelection = item
                showsStorySearch = false
            }
        }
        .onAppear {
            migrateAPIStatusDisplayStyleIfNeeded()
            ChatAppearancePresetStore.migrateCharacterThemesIfNeeded(for: bots)
            refreshDrafts()

            var didMigrateLegacyKeys = false
            for server in servers {
                if server.migrateAPIKeyToKeychainIfNeeded() {
                    didMigrateLegacyKeys = true
                }
            }
            if didMigrateLegacyKeys {
                try? modelContext.save()
            }

            apiManager.restoreLastSelectedServer(from: servers)
            lockSelectedPrivateFolderIfNeeded()
            
            if let server = apiManager.selectedServer {
                Task {
                    await refreshAPIStatus(for: server)
                }
            }
        }
        .onChange(of: apiManager.selectedServer?.uuid) { _, _ in
            guard let server = apiManager.selectedServer else {
                checkingAPIStatusServerUUID = nil
                checkingAPIStatusRequestUUID = nil
                return
            }

            Task {
                await refreshAPIStatus(for: server)
            }
        }
        .onChange(of: folderSignature) { _, _ in
            validateSelectedFolder()
        }
        .onChange(of: chatFolders.filter(\.isPrivate).flatMap(\.botIDStrings)) { _, _ in
            apiManager.replySessions.stopInaccessible(canAccess: canAccess)
        }
        .onChange(of: chatHistories.count) { oldCount, count in
            if count < oldCount { apiManager.replySessions.stopDeletedHistories(remaining: chatHistories) }
        }
        .onChange(of: chatFoldersEnabled) { _, isEnabled in
            if !isEnabled {
                selectedChatFolderID = ChatFolder.allFolderID
                privateChatAccess.lock()
            }
        }
        .onChange(of: selectedChatFolderID) { _, folderID in
            openingBotID = nil
            archivePull.cancel()
            isArchiveRevealed = false
            if !isPrivateFolderID(folderID) {
                privateChatAccess.lock()
            }
        }
        .environment(privateChatAccess)
        .onChange(of: privateChatAccess.isUnlocked) { _, unlocked in
            if !unlocked {
                chatHistoryCache = ChatHistoryCache()
                apiManager.replySessions.stopInaccessible(canAccess: canAccess)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .background else { return }
            openingBotID = nil
            showDeleteAlert = false
            botToDelete = nil
            chatHistoryCache = ChatHistoryCache()
            let hadPrivateAccess = privateChatAccess.isUnlocked || privateChatAccess.isAuthenticating
            privateChatAccess.lock()
            if hadPrivateAccess {
                editingMoment = nil
                showsStorySearch = false
                searchSelection = nil
                openingDestination = nil
                isArchiveRevealed = false
                selectedChatFolderID = ChatFolder.allFolderID
                chatNavigationPath.removeAll()
                showSheetSettings = false
                botForFolderAssignment = nil
            }
        }
        .onChange(of: chatNavigationPath) { _, path in
            openingBotID = nil
            if path.isEmpty {
                refreshDrafts()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: ChatDraftStore.didChangeNotification)) { notification in
            if let botID = notification.object as? UUID {
                refreshDraft(for: botID)
            } else {
                refreshDrafts()
            }
        }
    }

    private func createCharacter() {
        chatNavigationPath.append(.createCharacter)
    }

    private func openSettings() {
        showSheetSettings = true
    }

    private func openPersonas() {
        chatNavigationPath.append(.personas)
    }

    private func openChat(_ botID: UUID) {
        openingDestination = nil
        openingBotID = botID
    }

    private func openStory(_ destination: StoryDestination) {
        guard searchableIDs.contains(destination.botID) else { return }
        openingDestination = destination
        openingBotID = destination.botID
    }

    private func prepareChat(_ botID: UUID) async {
        defer {
            if openingBotID == botID, !Task.isCancelled { openingBotID = nil }
        }
        guard let bot = bots.first(where: { $0.id == botID }), canOpenChat(botID) else { return }
        let wasArchived = bot.isArchived
        do {
            let chat = try await PreparedChat(bot: bot, histories: chatHistories, context: modelContext,
                                              cache: chatHistoryCache, destination: openingDestination,
                                              sessions: apiManager.replySessions)
            guard !Task.isCancelled, openingBotID == botID, bot.modelContext === modelContext,
                  bot.isArchived == wasArchived, canOpenChat(botID) else { return }
            if let history = chat.history { ChatHistoryReader.remember(history) }
            chatNavigationPath.append(.chat(chat))
        } catch {
            guard !Task.isCancelled, openingBotID == botID else { return }
            showsChatOpenError = true
        }
    }

    private func canOpenChat(_ botID: UUID) -> Bool {
        !showSheetSettings && botForFolderAssignment == nil && !showDeleteAlert && canAccess(botID)
    }

    private func canAccess(_ botID: UUID) -> Bool {
        PrivateChatVisibility.canAccess(botID: botID, folders: chatFolders, isUnlocked: privateChatAccess.isUnlocked)
    }

    private func openArchive() {
        guard canShowArchive else { return }
        chatNavigationPath.append(.archive(archiveScope))
    }

    private func showArchiveRow() {
        setArchiveRowRevealed(true)
    }

    private func hideArchiveRow() {
        setArchiveRowRevealed(false)
    }

    private func setArchiveRowRevealed(_ isRevealed: Bool) {
        let animation: Animation = isRevealed ? .spring(duration: 0.35, bounce: 0.18) : .snappy(duration: 0.22)
        withAnimation(reduceMotion ? nil : animation) {
            isArchiveRevealed = isRevealed
        }
    }

    private var chatList: some View {
        let folder = selectedChatFolder
        let visible = visibleBots
        let pinnedBots = ChatFolderOrganization.pinnedBots(from: visible, in: folder)
        let pinnedIDs = Set(pinnedBots.map(\.id))
        let regular = visible.filter { !pinnedIDs.contains($0.id) }
        let showArchive = isArchiveRevealed && canShowArchive
        let archived = showArchive ? archiveScope.archivedBots(
            from: bots, folders: chatFolders, isPrivateAccessUnlocked: privateChatAccess.isUnlocked
        ) : []
        let order = ChatListOrdering(bots: visible + archived, histories: chatHistories,
                                     collectMomentsFor: showSavedMoments ? Set(visible.map(\.id)) : [])
        let regularBots = order.byLastConversation(regular)

        return List {
            if chatFoldersEnabled && !bots.isEmpty {
                FolderPickerView(
                    folders: chatFolders,
                    selectedFolderID: $selectedChatFolderID,
                    showsCounts: true,
                    countForFolder: folderCount,
                    requiresSelectionAuthorization: isPrivateFolderID,
                    canSelectFolder: canSelectFolder,
                    onSelectionDirectionChange: { direction in
                        folderNavigationDirection = direction
                    }
                )
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
            }

            if showArchive {
                let archiveNames = order.byLastConversation(archived).map(\.name)
                ChatArchiveEntryRow(
                    names: archiveNames,
                    openArchive: openArchive,
                    hideArchive: hideArchiveRow
                )
            }

            if !order.moments.isEmpty {
                HomeMoments(moments: order.moments, open: openStory) { editingMoment = $0 }
                    .id(selectedChatFolderID)
            }

            if pinnedBots.isEmpty {
                chatRows(regularBots, order: order)
            } else {
                Section {
                    chatRows(pinnedBots, order: order)
                        .onMove { source, destination in
                            movePinnedBots(pinnedBots, in: folder, from: source, to: destination)
                        }
                }

                if !regularBots.isEmpty {
                    Section("All chats") {
                        chatRows(regularBots, order: order)
                    }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if visible.isEmpty && !showArchive {
                VStack(spacing: 14) {
                    Image(systemName: bots.isEmpty ? "bubble.left.and.text.bubble.right" : "folder")
                        .font(.largeTitle).foregroundStyle(.tertiary)
                    Text(bots.isEmpty ? "Time to add someone new!" : emptyFolderMessage)
                        .font(.headline).multilineTextAlignment(.center).foregroundStyle(.secondary)
                    if bots.isEmpty {
                        Button("Add Character", systemImage: "plus", action: createCharacter)
                            .buttonStyle(.borderedProminent)
                            .accessibilityIdentifier("home.add-character")
                    }
                }
                .padding()
            }
        }
        .modifier(ChatArchivePullGesture(
            isEnabled: canShowArchive,
            isRevealed: isArchiveRevealed,
            pull: $archivePull,
            onReveal: showArchiveRow,
            onHide: hideArchiveRow
        ))
        .animation(.snappy(duration: 0.28), value: selectedChatFolderID)
        .alert("Could Not Archive Chat", isPresented: $showsArchiveError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The chat was not archived. Try again.")
        }
        .alert("Are you sure you want to delete this bot?", isPresented: $showDeleteAlert, presenting: botToDelete) { bot in
            Button("Yes, delete", role: .destructive) {
                deleteBot(bot)
            }
            Button("Cancel", role: .cancel) { botToDelete = nil }
        } message: { bot in
            Text("Bot \(bot.name) will be destroyed.")
        }
        .alert("Private Folder Locked", isPresented: $showsPrivateFolderAuthenticationAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(privateFolderAuthenticationMessage)
        }
        .alert(
            "Could Not Update Chat",
            isPresented: Binding(
                get: { chatUpdateError != nil },
                set: { if !$0 { chatUpdateError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { chatUpdateError = nil }
        } message: {
            Text(chatUpdateError ?? "The chat could not be updated.")
        }
    }

    private var emptyFolderMessage: String {
        guard let selectedChatFolder else { return "No chats in this folder." }
        return "No chats in \(selectedChatFolder.displayName)."
    }

    private func folderCount(_ folder: ChatFolder?) -> Int {
        PrivateChatVisibility.activeFolderCount(
            folder, bots: bots, folders: chatFolders, isUnlocked: privateChatAccess.isUnlocked
        )
    }

    private func chatRows(_ bots: [BotModel], order: ChatListOrdering) -> some DynamicViewContent {
        ForEach(bots) { bot in
            chatRow(for: bot, preview: order.preview(for: bot))
                .id("\(selectedChatFolderID)-\(bot.id.uuidString)")
                .transition(chatFolderListTransition)
        }
    }

    private func chatRow(for bot: BotModel, preview: ChatPreviewData) -> some View {
        ChatListRow(
            title: bot.name,
            subtitle: preview.subtitle,
            date: preview.dateText,
            isPinned: ChatFolderOrganization.isPinned(bot, in: selectedChatFolder),
            draft: draftsByBotID[bot.id],
            isGenerating: apiManager.replySessions.isGenerating(for: bot.id),
            avatarImage: bot.avatarImage
        )
        .contentShape(Rectangle())
        .onTapGesture {
            openChat(bot.id)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            pinButton(for: bot)
            archiveButton(for: bot)
        }
        .swipeActions(edge: .trailing) {
            if !chatFolders.isEmpty {
                Button {
                    botForFolderAssignment = bot
                } label: {
                    Label("Chat Folders", systemImage: "folder")
                }
                .tint(.blue)
            }

            Button {
                chatNavigationPath.append(.editCharacter(botID: bot.id))
            } label: {
                Label("Edit", systemImage: "pencil")
            }
            .tint(.orange)

            Button(role: .destructive) {
                guard canAccess(bot.id) else { return }
                botToDelete = bot
                showDeleteAlert = true
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
        .contextMenu {
            pinButton(for: bot)
            archiveButton(for: bot)
            if !chatFolders.isEmpty {
                Button {
                    botForFolderAssignment = bot
                } label: {
                    Label("Chat Folders", systemImage: "folder")
                }
            }
        }
    }

    private func archiveButton(for bot: BotModel) -> some View {
        Button("Archive", systemImage: "archivebox") {
            archiveChat(bot)
        }
        .tint(.indigo)
        .accessibilityIdentifier("chat.archive.action")
    }

    private func archiveChat(_ bot: BotModel) {
        guard canAccess(bot.id) else { return }
        bot.isArchived = true
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            showsArchiveError = true
        }
    }

    private func pinButton(for bot: BotModel) -> some View {
        let isPinned = ChatFolderOrganization.isPinned(bot, in: selectedChatFolder)
        return Button {
            togglePinned(bot)
        } label: {
            Label(isPinned ? "Unpin" : "Pin", systemImage: isPinned ? "pin.slash" : "pin")
        }
        .tint(.gray)
    }

    @MainActor
    private func deleteBot(_ bot: BotModel) {
        guard botToDelete === bot, bot.modelContext === modelContext, canAccess(bot.id) else { return }
        botToDelete = nil
        let botID = bot.id

        do {
            try ChatHistoryPersistence.deleteHistories(for: botID, context: modelContext)
            for folder in chatFolders where folder.contains(botID: botID) {
                folder.setContains(false, botID: botID)
            }
            modelContext.delete(bot)
            try modelContext.save()
            apiManager.replySessions.cancelAll(for: botID)
            _ = ChatDraftStore.removeDraft(for: botID)
        } catch {
            modelContext.rollback()
            chatUpdateError = error.localizedDescription
        }
    }

    private func refreshDrafts() {
        draftsByBotID = Dictionary(uniqueKeysWithValues: bots.compactMap { bot in
            ChatDraftStore.loadDraft(for: bot.id).map { (bot.id, $0) }
        })
    }

    private func refreshDraft(for botID: UUID) {
        if let draft = ChatDraftStore.loadDraft(for: botID) {
            draftsByBotID[botID] = draft
        } else {
            draftsByBotID.removeValue(forKey: botID)
        }
    }

    private func togglePinned(_ bot: BotModel) {
        guard bot.modelContext === modelContext, canAccess(bot.id) else { return }
        ChatFolderOrganization.togglePin(bot, in: selectedChatFolder, bots: bots)
        savePins()
    }

    private func movePinnedBots(_ pinned: [BotModel], in folder: ChatFolder?, from source: IndexSet, to destination: Int) {
        guard folder?.id == selectedChatFolder?.id,
              pinned.allSatisfy({ $0.modelContext === modelContext && canAccess($0.id) }) else { return }
        var ordered = pinned
        ordered.move(fromOffsets: source, toOffset: destination)
        ChatFolderOrganization.applyPinnedOrder(ordered, in: folder, bots: bots)
        savePins()
    }

    private func savePins() {
        do {
            try modelContext.save()
        } catch {
            modelContext.rollback()
            chatUpdateError = error.localizedDescription
        }
    }

    private func validateSelectedFolder() {
        guard selectedChatFolderID != ChatFolder.allFolderID else { return }
        if !chatFolders.contains(where: { $0.id.uuidString == selectedChatFolderID }) {
            selectedChatFolderID = ChatFolder.allFolderID
        }
    }

    @MainActor
    private func canSelectFolder(_ folderID: String) async -> Bool {
        guard isPrivateFolderID(folderID) else { return true }

        do {
            return try await privateChatAccess.authorize()
        } catch {
            privateFolderAuthenticationMessage = error.localizedDescription
            showsPrivateFolderAuthenticationAlert = true
            return false
        }
    }

    private func isPrivateFolderID(_ folderID: String) -> Bool {
        chatFolders.first { $0.id.uuidString == folderID }?.isPrivate == true
    }

    private func lockSelectedPrivateFolderIfNeeded() {
        guard isPrivateFolderID(selectedChatFolderID), !privateChatAccess.isUnlocked else { return }
        selectedChatFolderID = ChatFolder.allFolderID
    }

    private func migrateAPIStatusDisplayStyleIfNeeded() {
        guard !didMigrateAPIStatusDisplayStyle else { return }
        apiStatusDisplayStyleRawValue = legacyShowMainHubAPIStatus
            ? MainPageAPIStatusDisplayStyle.coloredDot.rawValue
            : MainPageAPIStatusDisplayStyle.hidden.rawValue
        didMigrateAPIStatusDisplayStyle = true
    }

    @MainActor
    private func refreshAPIStatus(for server: APIServer) async {
        let requestUUID = UUID()
        checkingAPIStatusServerUUID = server.uuid
        checkingAPIStatusRequestUUID = requestUUID

        await apiManager.ping(server: server, modelContext: modelContext)

        if checkingAPIStatusRequestUUID == requestUUID {
            checkingAPIStatusServerUUID = nil
            checkingAPIStatusRequestUUID = nil
        }
    }
}

#Preview("Empty Chats") {
    MainPage()
        .modelContainer(mainPagePreviewContainer())
        .environmentObject(APIManager())
        .environment(PersonaManager())
}

#Preview("All Chats") {
    MainPage()
        .modelContainer(mainPagePreviewContainer(seed: .regularOnly))
        .environmentObject(APIManager())
        .environment(PersonaManager())
}

#Preview("Pinned And All Chats") {
    MainPage()
        .modelContainer(mainPagePreviewContainer(seed: .pinnedAndRegular))
        .environmentObject(APIManager())
        .environment(PersonaManager())
}

private enum MainPagePreviewSeed {
    case empty
    case regularOnly
    case pinnedAndRegular
}

@MainActor
private func mainPagePreviewContainer(seed: MainPagePreviewSeed = .empty) -> ModelContainer {
    let container = StoreSchema.previewContainer()
    let context = container.mainContext

    switch seed {
    case .empty:
        break
    case .regularOnly:
        insertMainPagePreviewBots(
            regularBots: mainPageRegularPreviewBots(),
            pinnedBots: [],
            in: context
        )
    case .pinnedAndRegular:
        insertMainPagePreviewBots(
            regularBots: mainPageRegularPreviewBots(),
            pinnedBots: mainPagePinnedPreviewBots(),
            in: context
        )
    }

    try? context.save()
    return container
}

@MainActor
private func insertMainPagePreviewBots(
    regularBots: [BotModel],
    pinnedBots: [BotModel],
    in context: ModelContext
) {
    let allBots = pinnedBots + regularBots
    for bot in allBots {
        context.insert(bot)
        context.insert(mainPagePreviewHistory(for: bot))
    }
}

private func mainPagePinnedPreviewBots() -> [BotModel] {
    [
        BotModel(
            name: "Design Lead",
            subtitle: "Product UI review",
            date: "Apr 28, 2026",
            avatarSystemName: "paintpalette.fill",
            iconColorName: "purple",
            isPinned: true,
            pinnedSortIndex: 0,
            greeting: "Send screens or flows for review."
        ),
        BotModel(
            name: "Swift Mentor",
            subtitle: "iOS implementation notes",
            date: "Apr 27, 2026",
            avatarSystemName: "swift",
            iconColorName: "orange",
            isPinned: true,
            pinnedSortIndex: 1,
            greeting: "Ask about SwiftUI, SwiftData, and app structure."
        )
    ]
}

private func mainPageRegularPreviewBots() -> [BotModel] {
    [
        BotModel(
            name: "Travel Planner",
            subtitle: "Trip research",
            date: "Apr 26, 2026",
            avatarSystemName: "airplane.departure",
            iconColorName: "blue",
            isPinned: false,
            greeting: "Where are we going next?"
        ),
        BotModel(
            name: "Study Coach",
            subtitle: "Learning schedule",
            date: "Apr 25, 2026",
            avatarSystemName: "book.fill",
            iconColorName: "green",
            isPinned: false,
            greeting: "What topic are we covering today?"
        ),
        BotModel(
            name: "API Helper",
            subtitle: "Endpoint debugging",
            date: "Apr 24, 2026",
            avatarSystemName: "network",
            iconColorName: "cyan",
            isPinned: false,
            greeting: "Paste an API response or request."
        )
    ]
}

private func mainPagePreviewHistory(for bot: BotModel) -> ChatHistory {
    let now = Date()
    let messages = [
        ChatMessageEntity(
            text: "Can you help me continue this thread?",
            isUser: true,
            index: 0,
            timestamp: now.addingTimeInterval(-600)
        ),
        ChatMessageEntity(
            text: "Yes, I have the context and can pick up from the latest changes.",
            isUser: false,
            index: 1,
            timestamp: now
        )
    ]

    return ChatHistory(messages: messages, date: now, bot: bot)
}
