import SwiftUI

struct ChatHistoryRowView: View {
    let history: ChatHistory
    let botName: String
    let depth: Int
    let directBranchCount: Int
    let isExpanded: Bool
    let onSelect: (() -> Void)?
    let onToggleExpansion: () -> Void
    let onDelete: () -> Void
    var onEdit: () -> Void = {}

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            if depth > 0 {
                Image(systemName: "arrow.turn.down.right")
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 3)
                    .accessibilityHidden(true)
            }

            if let cover = history.storyCover, !dynamicTypeSize.isAccessibilitySize {
                StoryCover(data: cover, height: 46)
            }

            VStack(alignment: .leading, spacing: 6) {
                if let onSelect {
                    Button(action: onSelect) { preview }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens this conversation")
                } else {
                    preview
                }

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) {
                        messageCount
                        if directBranchCount > 0 { branchControl }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        messageCount
                        if directBranchCount > 0 { branchControl }
                    }
                }
            }
        }
        .padding(.leading, CGFloat(min(depth, 3)) * 12)
        .padding(.vertical, 6)
        .contextMenu {
            Button("Edit Story", systemImage: "pencil", action: onEdit)
            Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
        }
        .accessibilityAction(named: Text("Delete"), onDelete)
    }

    private var preview: some View {
        let messages = history.messages
        let last = messages.max { $0.index < $1.index }
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))

        return VStack(alignment: .leading, spacing: 6) {
            layout {
                Text(ChatMarkdownPreview.render(history.displayTitle, fallback: "Conversation"))
                    .font(.body.weight(.medium))
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                timestamp(last?.timestamp ?? history.date)
            }
            Text(messagePreview(last))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .multilineTextAlignment(.leading)
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var messageCount: some View {
        Text("\(history.messages.count) \(history.messages.count == 1 ? "message" : "messages")")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var branchControl: some View {
        Button(action: onToggleExpansion) {
            HStack(spacing: 5) {
                Image(systemName: "arrow.triangle.branch")
                Text("\(directBranchCount) \(directBranchCount == 1 ? "branch" : "branches")")
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold))
            }
            .font(.caption)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.tint)
        .accessibilityLabel("\(isExpanded ? "Collapse" : "Expand") \(directBranchCount) \(directBranchCount == 1 ? "branch" : "branches")")
        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
    }

    private func timestamp(_ date: Date) -> some View {
        Text(compactDate(date))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize()
            .accessibilityLabel(date.formatted(date: .complete, time: .shortened))
    }

    private func compactDate(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        if calendar.isDate(date, equalTo: .now, toGranularity: .year) {
            return date.formatted(.dateTime.month(.abbreviated).day())
        }
        return date.formatted(.dateTime.year().month(.abbreviated).day())
    }

    private func messagePreview(_ message: ChatMessageEntity?) -> AttributedString {
        guard let message else { return "No messages yet" }
        let author = message.isUser ? "You" : botName
        return AttributedString("\(author): ") + ChatMarkdownPreview.render(message.displayText, fallback: "No message text")
    }
}
