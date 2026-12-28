import SwiftUI

struct ChatOriginalsView: View {
    let lines: [ChatArchiveLine]
    let pinBudget: Int
    @Binding var pinned: [UUID]
    @State private var search = ""
    @State private var expanded: UUID?

    private var filtered: [ChatArchiveLine] {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return lines }
        return lines.filter { $0.text.localizedCaseInsensitiveContains(term) || "#\($0.number)" == term }
    }

    var body: some View {
        let tokens = lines.filter { pinned.contains($0.id) }.reduce(0) { $0 + $1.pinCost }
        List {
            Section {
                ForEach(filtered) { line in
                    row(line, usedTokens: tokens)
                }
            } header: {
                Text("\(pinned.count) of \(ChatContextRecall.maxPins) pinned · \(tokens.formatted()) / \(pinBudget.formatted()) tokens")
            } footer: {
                Text("Pinned text is included with every reply in this story. For a one-time reference, mention its number in chat, such as #12.")
            }
        }
        .navigationTitle("Original messages")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "Search text or message number")
        .overlay {
            if filtered.isEmpty { ContentUnavailableView.search(text: search) }
        }
    }

    private func row(_ line: ChatArchiveLine, usedTokens: Int) -> some View {
        let isPinned = pinned.contains(line.id)
        let fits = pinned.count < ChatContextRecall.maxPins && usedTokens + line.pinCost <= pinBudget
        return HStack(alignment: .top, spacing: 10) {
            Button {
                expanded = expanded == line.id ? nil : line.id
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text("#\(line.number) · \(line.isUser ? "You" : "Assistant")")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Text(verbatim: line.text)
                        .lineLimit(expanded == line.id ? nil : 3)
                        .multilineTextAlignment(.leading)
                        .font(.callout)
                    if !isPinned && !fits {
                        Text("Pin limit reached").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Button {
                if isPinned { pinned.removeAll { $0 == line.id } }
                else if fits { pinned.append(line.id) }
            } label: {
                Image(systemName: isPinned ? "pin.fill" : "pin")
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .disabled(!isPinned && !fits)
            .accessibilityLabel(isPinned ? "Unpin message \(line.number)" : "Pin message \(line.number)")
            .accessibilityIdentifier("compact.pin.\(line.number)")
        }
    }
}
