import SwiftData
import SwiftUI

struct StorySearchView: View {
    private struct Request: Equatable {
        let query: String
        let allowed: Set<UUID>
    }

    let allowed: Set<UUID>
    let isPrivate: Bool
    let open: (StoryDestination) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var query = ""
    @State private var results: [StoryMatch] = []
    @State private var searching = false
    @State private var failed = false
    @State private var showSearch = true

    private func emphasize(_ source: String, query: String) -> AttributedString {
        var value = ChatMarkdownPreview.render(source)
        if let match = value.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) {
            value[match].foregroundColor = .primary
            value[match].backgroundColor = .yellow.opacity(0.32)
        }
        return value
    }

    var body: some View {
        let request = Request(query: query.trimmingCharacters(in: .whitespacesAndNewlines), allowed: allowed)
        NavigationStack {
            List {
                ForEach(results.filter { allowed.contains($0.id.botID) }) { match in
                    Button { open(match.id) } label: {
                        HStack(alignment: .top, spacing: 12) {
                            if match.cover != nil { StoryCover(data: match.cover, height: 48) }
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(emphasize(match.character, query: request.query)).font(.headline)
                                    if match.archived {
                                        Image(systemName: "archivebox").foregroundStyle(.secondary)
                                            .accessibilityLabel("Archived")
                                    }
                                    Spacer()
                                    if let date = match.date {
                                        Text(date, format: .dateTime.month(.abbreviated).day().year())
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                if !match.title.isEmpty {
                                    Text(emphasize(match.title, query: request.query))
                                        .font(.subheadline.weight(.medium)).lineLimit(1)
                                }
                                if !match.excerpt.isEmpty, match.excerpt != match.title {
                                    Text(emphasize(match.excerpt, query: request.query))
                                        .font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("story.search.result")
                }
            }
            .listStyle(.plain)
            .overlay {
                if searching {
                    ProgressView()
                } else if failed {
                    ContentUnavailableView("Couldn’t Search Stories", systemImage: "exclamationmark.triangle")
                } else if request.query.isEmpty {
                    ContentUnavailableView("Find a Story", systemImage: "text.magnifyingglass",
                        description: Text(isPrivate ? "Search this private folder, including its archive."
                                          : "Search all characters, stories and messages, including archived chats."))
                } else if results.isEmpty {
                    ContentUnavailableView.search(text: request.query)
                }
            }
            .navigationTitle(isPrivate ? "Private Stories" : "Search Stories")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, isPresented: $showSearch, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Characters, titles or messages")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .task(id: request) {
                results = []
                failed = false
                searching = !request.query.isEmpty
                guard searching else { return }
                let container = context.container
                do {
                    try await Task.sleep(for: .milliseconds(210))
                    let reader = await Task.detached { StorySearch(modelContainer: container) }.value
                    let matches = try await reader.matches(request.query, allowed: request.allowed)
                    try Task.checkCancellation()
                    results = matches
                } catch {
                    guard !Task.isCancelled else { return }
                    failed = true
                }
                searching = false
            }
        }
    }
}
