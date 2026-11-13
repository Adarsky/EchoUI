import SwiftUI

struct ChatHistoryRowView: View {
    let history: ChatHistory
    let botName: String
    let depth: Int
    let directBranchCount: Int
    let isExpanded: Bool
    let onSelect: () -> Void
    let onToggleExpansion: () -> Void
    let onDelete: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let messages = history.messages.sorted { $0.index < $1.index }
        let title = conversationTitle(in: messages)
        let date = messages.last?.timestamp ?? history.date

        HStack(alignment: .top, spacing: 8) {
            if depth > 0 {
                Image(systemName: "arrow.turn.down.right")
                    .font(.subheadline)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 3)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 6) {
                Button(action: onSelect) {
                    VStack(alignment: .leading, spacing: 6) {
                        if dynamicTypeSize.isAccessibilitySize {
                            Text(title)
                                .font(.headline)
                                .lineLimit(2)
                            timestamp(date)
                        } else {
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(title)
                                    .font(.headline)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                timestamp(date)
                            }
                        }

                        Text(messagePreview(messages.last))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    .foregroundStyle(.primary)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens this conversation")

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
            Button("Delete", systemImage: "trash", role: .destructive, action: onDelete)
        }
        .accessibilityAction(named: Text("Delete"), onDelete)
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

    private func conversationTitle(in messages: [ChatMessageEntity]) -> String {
        guard let first = messages.first(where: { $0.isUser }) ?? messages.first else {
            return "Empty conversation"
        }
        let title = singleLine(first.displayText)
        return title.isEmpty ? "Conversation" : title
    }

    private func messagePreview(_ message: ChatMessageEntity?) -> String {
        guard let message else { return "No messages yet" }
        let text = singleLine(message.displayText)
        guard !text.isEmpty else { return "No message text" }
        return "\(message.isUser ? "You" : botName): \(text)"
    }

    private func singleLine(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }
}
