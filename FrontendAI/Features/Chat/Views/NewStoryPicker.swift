import SwiftUI
import SwiftData

struct NewStoryPicker: View {
    let scenarios: [StoryScenario]
    let defaultGreeting: String
    let personas: [PersonaModel]
    let globalPersona: PersonaModel?
    let start: (StoryScenario?, PersonaModel?) -> Bool
    @State private var personaID: UUID?
    @Environment(\.dismiss) private var dismiss
    @State private var failed = false

    var body: some View {
        NavigationStack {
            List {
                if !personas.isEmpty {
                    Picker("Persona", selection: $personaID) {
                        Text(globalPersona.map { "Default · \($0.name)" } ?? "Default").tag(UUID?.none)
                        ForEach(personas) { persona in
                            Text(persona.name).tag(Optional(persona.id))
                        }
                    }
                }
                Section("Scenarios") {
                    ForEach(scenarios) { item in
                        Button { choose(item) } label: {
                            HStack(spacing: 14) {
                                StoryCover(data: item.cover, height: 62)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(item.title).font(.headline)
                                    if !item.greeting.isEmpty {
                                        Text(CharacterTextFormatting.normalized(item.greeting))
                                            .font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
                                    }
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 4)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("scenario.start.\(item.id)")
                    }
                }
                Section {
                    Button { choose(nil) } label: {
                        Label("Standard Chat", systemImage: "bubble.left")
                    }
                } footer: {
                    if !defaultGreeting.isEmpty { Text(defaultGreeting).lineLimit(2) }
                }
            }
            .navigationTitle("Choose a Story")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .alert("Couldn’t Start Story", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            } message: { Text("Your original conversation is unchanged. Please try again.") }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func choose(_ scenario: StoryScenario?) {
        if start(scenario, personas.first { $0.id == personaID }) { dismiss() }
        else { failed = true }
    }
}

extension ChatView {
    func offerFirstStoryIfNeeded() {
        guard !didOfferInitialStory, !isPreviewSeeded, hasLoadedInitialHistory,
              currentHistory == nil, currentBotModel?.scenarios.isEmpty == false else { return }
        didOfferInitialStory = true
        choosingInitialStory = true
        showPersonaPickerForNewChat = true
    }

    @MainActor
    func beginStory(_ story: StoryScenario?, persona: PersonaModel?) -> Bool {
        guard let currentBotModel, canAccessCurrentChat, !isLoadingHistory, !historyLoadFailed else { return false }
        if isGenerating { cancelGeneration() }
        // The default greeting shown behind the first picker is not a second story.
        guard (choosingInitialStory && currentHistory == nil) || saveChatHistory() else { return false }
        if let story {
            let history = story.start(for: currentBotModel, personaID: persona?.id, hasPersonaOverride: persona != nil)
            modelContext.insert(history)
            do {
                try modelContext.save()
            } catch {
                modelContext.rollback()
                return false
            }
            loadSelectedHistory(history)
        } else {
            resetConversation(persona: persona, hasPersonaOverride: persona != nil)
        }
        choosingInitialStory = false
        toasts.show(.newChat)
        return true
    }
}
