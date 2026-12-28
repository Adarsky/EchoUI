import SwiftUI
import SwiftData

struct ProfileLibrary: View {
    let botID: UUID
    let activeID: PersistentIdentifier?
    let open: (StoryDestination) -> Void
    let customize: (ChatMoment) -> Void
    @Query private var histories: [ChatHistory]
    @Query private var folders: [ChatFolder]
    @Environment(PrivateChatAccess.self) private var access: PrivateChatAccess?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false

    init(botID: UUID, activeID: PersistentIdentifier?, open: @escaping (StoryDestination) -> Void,
         customize: @escaping (ChatMoment) -> Void) {
        self.botID = botID
        self.activeID = activeID
        self.open = open
        self.customize = customize
        _histories = Query(filter: #Predicate<ChatHistory> { $0.botID == botID },
                           sort: \.date, order: .reverse)
    }

    var body: some View {
        if PrivateChatVisibility.canAccess(botID: botID, folders: folders, isUnlocked: access?.isUnlocked == true) {
            let moments = ChatMoment.collect(histories: histories, allowed: [botID])
            Section {
                Button {
                    withAnimation(reduceMotion ? nil : .snappy) { expanded.toggle() }
                } label: {
                    HStack {
                        Label("Bookmarks", systemImage: "bookmark")
                        Spacer()
                        Text(moments.count.formatted()).foregroundStyle(.secondary).monospacedDigit()
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary).rotationEffect(.degrees(expanded ? 90 : 0))
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Bookmarks, \(moments.count)")
                .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                .accessibilityIdentifier("character.bookmarks")

                if expanded {
                    if moments.isEmpty {
                        Text("Touch and hold a message, then choose Bookmark to save it here.")
                            .font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 4)
                            .accessibilityIdentifier("character.bookmarks.empty")
                    }
                    ForEach(moments) { moment in
                        MomentCard(moment: moment, open: open, customize: customize)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 5, leading: 8, bottom: 5, trailing: 8))
                    }
                }
            }
            if let history = histories.first(where: { $0.persistentModelID == activeID }) {
                SharedPhotosSection(history: history)
            }
        }
    }
}
