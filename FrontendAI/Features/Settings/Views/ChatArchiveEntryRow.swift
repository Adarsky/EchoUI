import SwiftUI

struct ChatArchiveEntryRow: View {
    let names: [String]
    let openArchive: () -> Void
    let hideArchive: () -> Void

    var body: some View {
        let title = String(localized: "Archive")
        let subtitle = names.isEmpty ? String(localized: "No archived chats") : names.joined(separator: ", ")

        Button(action: openArchive) {
            ChatListRow(
                title: title,
                subtitle: subtitle,
                date: "",
                isPinned: false,
                avatarImage: Image(systemName: "archivebox.fill"),
                avatarBackground: Color(uiColor: .systemGray4),
                subtitleUsesMarkdown: false
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(subtitle)
        .accessibilityAction(named: Text("Hide Archive"), hideArchive)
        .accessibilityIdentifier("home.archive.row")
        .listRowBackground(Color(uiColor: .secondarySystemBackground))
    }
}
