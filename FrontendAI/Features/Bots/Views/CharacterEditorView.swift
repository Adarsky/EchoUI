import PhotosUI
import SwiftData
import SwiftUI

struct CharacterEditorView: View {
    let bot: BotModel?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var draft: CharacterDraft
    @State private var editingScenario: StoryScenario?
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var errorTitle = ""
    @State private var errorMessage = ""
    @State private var showsError = false
    @FocusState private var focusedField: CharacterEditorField?

    init(bot: BotModel? = nil) {
        self.bot = bot
        _draft = State(initialValue: CharacterDraft(bot: bot))
    }

    private var validationMessage: String? {
        draft.validationMessage(requiresPhoto: bot == nil)
    }

    private var hasChanges: Bool {
        bot.map { draft.hasChanges(from: $0) } ?? true
    }

    private var canSave: Bool {
        validationMessage == nil && hasChanges && selectedPhoto == nil
    }

    var body: some View {
        Form {
            Section {
                CharacterAvatarPicker(
                    selection: $selectedPhoto,
                    avatarData: draft.avatarData,
                    avatarSystemName: bot?.avatarSystemName ?? "person.crop.circle.fill",
                    requiresPhoto: bot == nil,
                    isLoading: selectedPhoto != nil
                )
                .listRowBackground(Color.clear)
            }

            Section {
                TextField("e.g. Luna", text: $draft.name)
                    .accessibilityLabel("Name")
                    .focused($focusedField, equals: .name)
                    .submitLabel(.next)
                    .textInputAutocapitalization(.words)
                    .onSubmit { focusedField = .greeting }
            } header: {
                Text("Name")
            } footer: {
                Text("Required. Up to \(BotModel.maxNameLength) characters.")
            }

            CharacterTextEditorSection(
                title: "Greeting",
                placeholder: "How does the character start a chat?",
                footer: "Optional. The first message in a new chat.",
                text: $draft.greeting,
                focusedField: $focusedField,
                field: .greeting
            )

            CharacterTextEditorSection(
                title: "Description",
                placeholder: "Describe personality, style and behavior…",
                footer: validationMessage ?? (hasChanges ? "Required. Defines how your character responds." : "No changes to save."),
                text: $draft.description,
                focusedField: $focusedField,
                field: .description,
                prefersExpandedEditor: true
            )

            ScenarioEditor(scenarios: $draft.scenarios, editing: $editingScenario)
        }
        .sheet(item: $editingScenario) { scenario in
            ScenarioForm(draft: scenario) { updated in
                if let index = draft.scenarios.firstIndex(where: { $0.id == updated.id }) {
                    draft.scenarios[index] = updated
                } else {
                    draft.scenarios.append(updated)
                }
            }
        }
        .navigationTitle(bot == nil ? "New Character" : "Edit Character")
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(bot == nil ? "Create" : "Save", role: .confirm, action: save)
                    .disabled(!canSave)
                    .keyboardShortcut("s", modifiers: .command)
                    .accessibilityHint(validationMessage ?? (hasChanges ? "Saves this character." : "No changes to save."))
            }
            if focusedField != nil {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done", action: dismissKeyboard)
                }
            }
        }
        .onChange(of: draft.name) { _, newValue in
            let clampedName = BotModel.clampedName(newValue)
            if clampedName != newValue {
                draft.name = clampedName
            }
        }
        .modifier(AvatarPhotoEditor(selection: $selectedPhoto, data: $draft.avatarData, dismissKeyboard: dismissKeyboard))
        .alert(errorTitle, isPresented: $showsError) { } message: {
            Text(errorMessage)
        }
    }

    private func dismissKeyboard() {
        focusedField = nil
    }

    private func save() {
        guard canSave else { return }
        focusedField = nil
        do {
            try draft.save(in: modelContext, editing: bot)
            dismiss()
        } catch {
            showError(
                title: "Couldn’t Save Character",
                message: "Your changes are still here. Please try saving again.\n\n\(error.localizedDescription)"
            )
        }
    }

    private func showError(title: String, message: String) {
        errorTitle = title
        errorMessage = message
        showsError = true
    }
}

#Preview {
    NavigationStack {
        CharacterEditorView()
    }
    .modelContainer(for: BotModel.self, inMemory: true)
}

#Preview("Edit Character") {
    NavigationStack {
        CharacterEditorView(
            bot: BotModel(
                name: "Luna",
                subtitle: "A thoughtful creative partner who turns ideas into clear next steps.",
                date: "Sep 7, 2026",
                avatarSystemName: "sparkles",
                iconColorName: "purple",
                isPinned: false,
                greeting: "Hi! What would you like to create today?"
            )
        )
    }
    .modelContainer(for: BotModel.self, inMemory: true)
}
