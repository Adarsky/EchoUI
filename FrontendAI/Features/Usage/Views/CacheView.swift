import SwiftUI
import SwiftData

struct CacheView: View {
    @Environment(\.modelContext) private var modelContext
    private var usage = UsageQuery()
    @State private var rowPendingDeletion: CacheRow?
    @State private var isShowingDeleteConfirmation = false
    @State private var isShowingClearAllConfirmation = false
    @State private var deletionError: String?
    @State private var isShowingDeletionError = false

    var body: some View {
        let visible = usage.visible
        let rows = CacheRow.makeRows(bots: visible.bots, histories: visible.histories)
        let totalBytes = rows.first?.totalBytes ?? 0
        let totalMessages = rows.reduce(0) { $0 + $1.messageCount }

        List {
            Section {
                VStack(alignment: .leading, spacing: UsageStyle.spacing) {
                    UsageHero(
                        eyebrow: "On this device",
                        value: CacheByteFormatter.string(for: totalBytes),
                        description: "Estimated space used by saved conversations.",
                        systemImage: "internaldrive"
                    )
                    if !rows.isEmpty {
                        CacheDistributionView(rows: rows)
                        Divider()
                        UsageMetricPair(
                            firstTitle: "Saved chats", firstValue: visible.histories.count.formatted(),
                            secondTitle: "Messages", secondValue: totalMessages.formatted()
                        )
                    }
                }
                .listRowInsets(UsageStyle.rowInsets)
            } footer: {
                Text("Includes message text and saved reply variants. Images, app files, and database overhead are excluded.")
            }

            if rows.isEmpty {
                ContentUnavailableView(
                    "No Saved Chats", systemImage: "tray",
                    description: Text("Your storage breakdown will appear after you start a conversation.")
                )
                .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(rows) { row in
                        NavigationLink {
                            if let bot = row.bot {
                                ChatHistoryListView(botID: bot.id, botName: bot.name)
                            } else {
                                OrphanedCacheDetailView(row: row)
                            }
                        } label: {
                            UsageCharacterRow(
                                bot: row.bot, title: row.title,
                                value: CacheByteFormatter.string(for: row.byteCount),
                                detail: "\(row.historyCount.formatted()) chats · \(row.percentText) of storage",
                                share: row.share
                            )
                        }
                        .listRowInsets(UsageStyle.rowInsets)
                        .swipeActions(edge: .trailing) {
                            Button("Delete", systemImage: "trash", role: .destructive) {
                                rowPendingDeletion = row
                                isShowingDeleteConfirmation = true
                            }
                        }
                    }
                } header: {
                    UsageSectionHeading(title: "Storage by character", subtitle: "Largest first · Tap to explore saved chats")
                }

                Section {
                    Button("Delete Visible Saved Chats", systemImage: "trash", role: .destructive) {
                        isShowingClearAllConfirmation = true
                    }
                    .frame(minHeight: 44)
                } footer: {
                    Text("Permanently removes conversations. Characters, personas, and API settings are kept.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .contentMargins(.top, UsageStyle.spacing, for: .scrollContent)
        .navigationTitle("Storage Usage")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Delete saved chats?", isPresented: $isShowingDeleteConfirmation) {
            Button("Delete", role: .destructive, action: deleteSelectedHistories)
            Button("Cancel", role: .cancel) { rowPendingDeletion = nil }
        } message: {
            Text("This permanently removes saved histories for \(rowPendingDeletion?.title ?? "this character"). The character itself is kept.")
        }
        .alert("Delete visible saved chats?", isPresented: $isShowingClearAllConfirmation) {
            Button("Delete All", role: .destructive) { deleteHistories(usage.visibleHistories) }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This permanently removes the saved chats currently visible here. Locked private chats are kept.")
        }
        .onChange(of: usage.isUnlocked) { _, unlocked in
            if !unlocked {
                rowPendingDeletion = nil
                isShowingDeleteConfirmation = false
                isShowingClearAllConfirmation = false
            }
        }
        .alert("Could Not Delete Chats", isPresented: $isShowingDeletionError) { } message: {
            Text(deletionError ?? "Please try again.")
        }
    }

    private func deleteSelectedHistories() {
        defer { rowPendingDeletion = nil }
        guard let rowPendingDeletion, usage.canAccess(botID: rowPendingDeletion.id) else { return }
        deleteHistories(rowPendingDeletion.histories)
    }

    private func deleteHistories(_ histories: [ChatHistory]) {
        do {
            try ChatHistoryPersistence.delete(histories, context: modelContext)
            try modelContext.save()
        } catch {
            modelContext.rollback()
            deletionError = error.localizedDescription
            isShowingDeletionError = true
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        CacheView()
    }
    .modelContainer(UsagePreviewData.container)
}

#Preview("Empty") {
    NavigationStack {
        CacheView()
    }
    .modelContainer(UsagePreviewData.makeContainer(empty: true))
}

#endif
