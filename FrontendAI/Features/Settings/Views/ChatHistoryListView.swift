import SwiftUI
import SwiftData

struct ChatHistoryListView: View {
    let botID: UUID
    let botName: String
    var onSelectHistory: ((ChatHistory) -> Void)? = nil
    var onDeleteHistory: ((PersistentIdentifier) -> Void)? = nil

    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(PrivateChatAccess.self) private var privateChatAccess: PrivateChatAccess?
    @Query private var folders: [ChatFolder]

    @State private var histories: [ChatHistory] = []
    @State private var expandedHistoryIDs: Set<UUID> = []
    @State private var operationError: String?
    @State private var editing: ChatHistory?

    private var canAccessHistory: Bool {
        PrivateChatVisibility.canAccess(botID: botID, folders: folders, isUnlocked: privateChatAccess?.isUnlocked == true)
    }

    private enum HistoryBucket: String {
        case last3Days = "Last 3 Days"
        case thisWeek = "Last 7 Days"
        case lastMonth = "Last 30 Days"
        case moreThanMonthAgo = "Older"
    }

    private struct SectionGroup: Identifiable {
        let id: HistoryBucket
        var entries: [BranchListEntry<ChatHistory>]
    }

    var body: some View {
        List {
            if canAccessHistory, !histories.isEmpty {
                Section {
                    Text("\(botName) · \(histories.count) \(histories.count == 1 ? "conversation" : "conversations")")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .listRowSeparator(.hidden)
                }
            }

            ForEach(canAccessHistory ? sectionedHistories : []) { section in
                Section {
                    ForEach(section.entries) { entry in
                        ChatHistoryRowView(
                            history: entry.item,
                            botName: botName,
                            depth: entry.depth,
                            directBranchCount: entry.childCount,
                            isExpanded: entry.isExpanded,
                            onSelect: onSelectHistory.map { select in
                                { if canAccessHistory { select(entry.item) } }
                            },
                            onToggleExpansion: {
                                toggleExpansion(for: entry.item)
                            },
                            onDelete: {
                                deleteHistory(entry.item)
                            },
                            onEdit: { editing = entry.item }
                        )
                        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                        .swipeActions(edge: .trailing) {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                deleteHistory(entry.item)
                            }
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: false) {
                            Button("Edit Story", systemImage: "pencil") { editing = entry.item }.tint(.indigo)
                        }
                    }
                } header: {
                    Text(section.id.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .textCase(nil)
                }
            }
        }
        .listStyle(.plain)
        .listSectionSpacing(8)
        .overlay {
            if !canAccessHistory {
                ContentUnavailableView("Private Chat Locked", systemImage: "lock",
                                       description: Text("Unlock the Private folder to view this history."))
            } else if histories.isEmpty {
                ContentUnavailableView(
                    "No Conversations Yet",
                    systemImage: "clock",
                    description: Text("Your conversations with \(botName) will appear here.")
                )
            }
        }
        .navigationTitle("History")
        .sheet(item: $editing) { history in
            if canAccessHistory { StoryDetailsEditor(history: history) }
        }
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: loadHistory)
        .onChange(of: canAccessHistory) { _, allowed in
            if allowed { loadHistory() }
            else { editing = nil; histories = []; expandedHistoryIDs = [] }
        }
        .alert("Could Not Update History", isPresented: Binding(
            get: { operationError != nil }, set: { if !$0 { operationError = nil } }
        )) { Button("OK", role: .cancel) { operationError = nil } }
        message: { Text(operationError ?? "Please try again.") }
    }

    private func loadHistory() {
        guard canAccessHistory else { histories = []; return }
        do {
            var descriptor = FetchDescriptor<ChatHistory>(predicate: #Predicate { $0.botID == botID })
            descriptor.relationshipKeyPathsForPrefetching = [\.messages]
            histories = try modelContext.fetch(descriptor)
                .map { ($0, displayDate(for: $0)) }
                .sorted { $0.1 > $1.1 }
                .map(\.0)
        } catch {
            operationError = "The saved histories could not be loaded. Please try again."
        }
    }

    private var sectionedHistories: [SectionGroup] {
        let entries = BranchListEntry.visible(
            in: histories, expanded: expandedHistoryIDs, key: \.historyID, parent: \.parentHistoryID
        )
        let calendar = Calendar.current
        let now = Date.now
        let thresholds: [(HistoryBucket, Date)] = [
            (.last3Days, calendar.date(byAdding: .day, value: -3, to: now) ?? now),
            (.thisWeek, calendar.date(byAdding: .day, value: -7, to: now) ?? now),
            (.lastMonth, calendar.date(byAdding: .day, value: -30, to: now) ?? now)
        ]
        var sections: [SectionGroup] = []
        for entry in entries {
            if entry.depth == 0 {
                let date = displayDate(for: entry.item)
                let bucket = thresholds.first { date >= $0.1 }?.0 ?? .moreThanMonthAgo
                if sections.last?.id != bucket {
                    sections.append(SectionGroup(id: bucket, entries: []))
                }
            }
            sections[sections.count - 1].entries.append(entry)
        }
        return sections
    }

    private func toggleExpansion(for history: ChatHistory) {
        guard let historyID = history.historyID else { return }

        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            expandedHistoryIDs.formSymmetricDifference([historyID])
        }
    }

    private func displayDate(for history: ChatHistory) -> Date {
        let lastMessage = history.messages.max(by: { $0.index < $1.index })
        return lastMessage?.timestamp ?? history.date
    }

    private func deleteHistory(_ history: ChatHistory) {
        guard canAccessHistory else { return }
        do {
            let id = history.persistentModelID
            let historyID = history.historyID
            try ChatHistoryPersistence.deleteAndSave(history, context: modelContext)
            histories.removeAll { $0 === history }
            if let historyID { expandedHistoryIDs.remove(historyID) }
            onDeleteHistory?(id)
        } catch {
            operationError = "The conversation could not be deleted. Your history has been restored. Please try again."
        }
    }
}

#Preview("Temple Chats") {
    NavigationStack {
        ChatHistoryListView(
            botID: templePreviewBotID,
            botName: "Temple Guide"
        )
    }
    .modelContainer(templeChatHistoryPreviewContainer)
}

private let templePreviewBotID = UUID(uuidString: "E6C3D6D3-B9D8-4E2A-9AAE-7A6E8A5B7D19")!

@MainActor
private let templeChatHistoryPreviewContainer: ModelContainer = {
    let schema = Schema([BotModel.self, ChatHistory.self, ChatFolder.self, ChatMessageEntity.self])
    let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    let container = try! ModelContainer(for: schema, configurations: [configuration])
    let context = container.mainContext

    let bot = BotModel(
        id: templePreviewBotID,
        name: "Temple Guide",
        subtitle: "Ancient sites and stories",
        date: "11.03.2026",
        avatarSystemName: "building.columns.fill",
        iconColorName: "orange",
        isPinned: true,
        greeting: "Ask me about temples, rituals, and travel routes."
    )
    context.insert(bot)

    let calendar = Calendar.current
    let now = Date()

    let templePrompts: [String] = [
        "Opening hours for the hill temple?",
        "What should I wear for morning prayer?",
        "Best route between the river shrine and old pagoda?",
        "Which temple has the oldest mural?",
        "Any etiquette for photography inside sanctuaries?",
        "Can I attend the evening lamp ceremony?",
        "Quietest time to visit the lotus temple?",
        "Recommended temples for a half-day walk?",
        "Where can I leave shoes near the main gate?",
        "What offerings are appropriate for first-time visitors?"
    ]

    let templeReplies: [String] = [
        "It opens at 6:00 AM and closes after sunset, around 7:15 PM this season.",
        "Use covered shoulders and knees, and carry a light scarf for shrine halls.",
        "Start at the riverside shrine, then take East Stone Road to avoid steep stairs.",
        "The western sanctuary houses murals from the 14th century restoration period.",
        "Photos are allowed in courtyards, but disable flash inside prayer chambers.",
        "Yes, visitors may watch quietly from the outer ring after 6:30 PM.",
        "Arrive between 7:00 and 8:00 AM for fewer crowds and cooler weather.",
        "Try the bell tower, moon court, and cedar hall in that order.",
        "Use the free shelves by Gate C; attendants can provide a token.",
        "Flowers, fruit, or incense are welcome. Keep offerings simple and respectful."
    ]

    let totalChats = 36
    for i in 0..<totalChats {
        let daysAgo: Int
        switch i {
        case 0..<12:
            daysAgo = i % 3
        case 12..<22:
            daysAgo = 3 + (i - 12) % 4
        case 22..<30:
            daysAgo = 8 + (i - 22) * 2
        default:
            daysAgo = 40 + (i - 30) * 9
        }

        let chatDate = calendar.date(byAdding: .day, value: -daysAgo, to: now) ?? now
        let prompt = templePrompts[i % templePrompts.count]
        let reply = templeReplies[i % templeReplies.count]

        let messages = [
            ChatMessageEntity(
                text: "\(prompt) (Trip #\(i + 1))",
                isUser: true,
                index: 0,
                timestamp: calendar.date(byAdding: .minute, value: -8, to: chatDate)
            ),
            ChatMessageEntity(
                text: reply,
                isUser: false,
                index: 1,
                timestamp: calendar.date(byAdding: .minute, value: -7, to: chatDate)
            ),
            ChatMessageEntity(
                text: "Any nearby tea house after that?",
                isUser: true,
                index: 2,
                timestamp: calendar.date(byAdding: .minute, value: -4, to: chatDate)
            ),
            ChatMessageEntity(
                text: "Yes, Cedar Tea Room is a 5-minute walk from the south exit.",
                isUser: false,
                index: 3,
                timestamp: chatDate
            )
        ]

        context.insert(ChatHistory(messages: messages, date: chatDate, bot: bot))
    }

    try? context.save()
    return container
}()
