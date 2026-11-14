import SwiftUI
import SwiftData

struct ChatHistoryListView: View {
    let botID: UUID
    let botName: String
    var onSelectHistory: ((ChatHistory) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(PrivateChatAccess.self) private var privateChatAccess: PrivateChatAccess?
    @Query private var folders: [ChatFolder]

    @State private var histories: [ChatHistory] = []
    @State private var expandedHistoryIDs: Set<UUID> = []
    @State private var operationError: String?

    private var canAccessHistory: Bool {
        PrivateChatVisibility.canAccess(botID: botID, folders: folders, isUnlocked: privateChatAccess?.isUnlocked == true)
    }

    private enum HistoryBucket: String, CaseIterable, Identifiable {
        case last3Days = "Last 3 Days"
        case thisWeek = "Last 7 Days"
        case lastMonth = "Last 30 Days"
        case moreThanMonthAgo = "Older"

        var id: String { rawValue }
    }

    private struct SectionGroup: Identifiable {
        let bucket: HistoryBucket
        let items: [ChatHistory]

        var id: String { bucket.id }
        var title: String { bucket.rawValue }
    }

    private struct HistoryTreeEntry: Identifiable {
        let history: ChatHistory
        let depth: Int
        let directBranchCount: Int

        var id: PersistentIdentifier { history.persistentModelID }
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
                    ForEach(historyTreeEntries(startingWith: section.items)) { entry in
                        ChatHistoryRowView(
                            history: entry.history,
                            botName: botName,
                            depth: entry.depth,
                            directBranchCount: entry.directBranchCount,
                            isExpanded: isExpanded(entry.history),
                            onSelect: {
                                guard canAccessHistory else { return }
                                if let onSelectHistory {
                                    onSelectHistory(entry.history)
                                } else {
                                    dismiss()
                                }
                            },
                            onToggleExpansion: {
                                toggleExpansion(for: entry.history)
                            },
                            onDelete: {
                                deleteHistory(entry.history)
                            }
                        )
                        .listRowInsets(EdgeInsets(top: 8, leading: 20, bottom: 8, trailing: 20))
                        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
                        .swipeActions(edge: .trailing) {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                deleteHistory(entry.history)
                            }
                        }
                    }
                } header: {
                    Text(section.title)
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
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: loadHistory)
        .onChange(of: canAccessHistory) { _, allowed in
            if allowed { loadHistory() }
            else { histories = []; expandedHistoryIDs = [] }
        }
        .alert("Could Not Update History", isPresented: Binding(
            get: { operationError != nil }, set: { if !$0 { operationError = nil } }
        )) { Button("OK", role: .cancel) { operationError = nil } }
        message: { Text(operationError ?? "Please try again.") }
    }

    private func loadHistory() {
        guard canAccessHistory else { histories = []; return }
        Task {
            guard canAccessHistory else { return }
            do {
                let descriptor = FetchDescriptor<ChatHistory>(
                    predicate: #Predicate { $0.botID == botID },
                    sortBy: [SortDescriptor(\.date, order: .reverse)]
                )
                let fetched = try modelContext.fetch(descriptor)
                histories = fetched.sorted { displayDate(for: $0) > displayDate(for: $1) }
            } catch {
                operationError = "The saved histories could not be loaded. Please try again."
            }
        }
    }

    private var sectionedHistories: [SectionGroup] {
        var grouped: [HistoryBucket: [ChatHistory]] = [:]
        for bucket in HistoryBucket.allCases {
            grouped[bucket] = []
        }

        for history in rootHistories {
            let bucket = bucket(for: displayDate(for: history))
            grouped[bucket, default: []].append(history)
        }

        return HistoryBucket.allCases.compactMap { bucket in
            guard let items = grouped[bucket], !items.isEmpty else { return nil }
            return SectionGroup(
                bucket: bucket,
                items: items.sorted { displayDate(for: $0) > displayDate(for: $1) }
            )
        }
    }

    private var rootHistories: [ChatHistory] {
        let knownHistoryIDs = Set(histories.compactMap(\.historyID))
        return histories.filter { history in
            guard let parentHistoryID = history.parentHistoryID else { return true }
            return !knownHistoryIDs.contains(parentHistoryID)
        }
    }

    private func historyTreeEntries(startingWith roots: [ChatHistory]) -> [HistoryTreeEntry] {
        var entries: [HistoryTreeEntry] = []
        var visited: Set<PersistentIdentifier> = []

        for root in roots {
            appendHistoryTree(
                root,
                depth: 0,
                visited: &visited,
                entries: &entries
            )
        }

        return entries
    }

    private func appendHistoryTree(
        _ history: ChatHistory,
        depth: Int,
        visited: inout Set<PersistentIdentifier>,
        entries: inout [HistoryTreeEntry]
    ) {
        guard visited.insert(history.persistentModelID).inserted else { return }

        let branches = directBranches(of: history)
        entries.append(
            HistoryTreeEntry(
                history: history,
                depth: depth,
                directBranchCount: branches.count
            )
        )

        guard isExpanded(history) else { return }
        for branch in branches {
            appendHistoryTree(
                branch,
                depth: depth + 1,
                visited: &visited,
                entries: &entries
            )
        }
    }

    private func directBranches(of history: ChatHistory) -> [ChatHistory] {
        guard let historyID = history.historyID else { return [] }
        return histories
            .filter { $0.parentHistoryID == historyID }
            .sorted { displayDate(for: $0) > displayDate(for: $1) }
    }

    private func isExpanded(_ history: ChatHistory) -> Bool {
        guard let historyID = history.historyID else { return false }
        return expandedHistoryIDs.contains(historyID)
    }

    private func toggleExpansion(for history: ChatHistory) {
        guard let historyID = history.historyID else { return }

        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            if expandedHistoryIDs.contains(historyID) {
                expandedHistoryIDs.remove(historyID)
            } else {
                expandedHistoryIDs.insert(historyID)
            }
        }
    }

    private func bucket(for date: Date) -> HistoryBucket {
        let calendar = Calendar.current
        let now = Date()
        let threeDaysAgo = calendar.date(byAdding: .day, value: -3, to: now) ?? now
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: now) ?? now
        let monthAgo = calendar.date(byAdding: .day, value: -30, to: now) ?? now

        if date >= threeDaysAgo {
            return .last3Days
        }
        if date >= weekAgo {
            return .thisWeek
        }
        if date >= monthAgo {
            return .lastMonth
        }
        return .moreThanMonthAgo
    }

    private func displayDate(for history: ChatHistory) -> Date {
        let lastMessage = history.messages.max(by: { $0.index < $1.index })
        return lastMessage?.timestamp ?? history.date
    }

    private func deleteHistory(_ history: ChatHistory) {
        guard canAccessHistory else { return }
        do {
            try ChatHistoryPersistence.deleteAndSave(history, context: modelContext)
            loadHistory()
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
