import PhotosUI
import SwiftData
import SwiftUI

struct PersonaEditorView: View {
    let source: PersonaModel?
    let isFork: Bool
    var onCreate: ((PersonaModel) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @State private var name: String
    @State private var prompt: String
    @State private var avatarData: Data?
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var editorError: String?
    @FocusState private var focusedField: Field?

    private enum Field {
        case name
        case prompt
    }

    init(source: PersonaModel? = nil, isFork: Bool = false, onCreate: ((PersonaModel) -> Void)? = nil) {
        self.source = source
        self.isFork = isFork
        self.onCreate = onCreate
        _name = State(initialValue: source.map { isFork ? "\($0.name) Fork" : $0.name } ?? "")
        _prompt = State(initialValue: source?.systemPrompt ?? "")
        _avatarData = State(initialValue: source?.avatarData)
    }

    private var hasChanges: Bool {
        guard let source, !isFork else { return true }
        return name != source.name || prompt != source.systemPrompt || avatarData != source.avatarData
    }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && hasChanges
            && selectedPhoto == nil
    }

    private var title: String {
        if isFork { return "Fork Persona" }
        return source == nil ? "New Persona" : "Edit Persona"
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                        PersonaAvatar(name: name, data: avatarData, size: 100)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "camera.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(.white)
                                    .frame(width: 32, height: 32)
                                    .background(.tint, in: .circle)
                                    .padding(3)
                                    .background(Color(.systemGroupedBackground), in: .circle)
                            }
                            .overlay {
                                if selectedPhoto != nil { ProgressView().tint(.white) }
                            }
                    }
                    .buttonStyle(.plain)
                    .disabled(selectedPhoto != nil)
                    .accessibilityLabel(avatarData == nil ? "Choose persona photo" : "Change persona photo")
                    if isFork, let source {
                        Label("Fork of \(source.name)", systemImage: "arrow.triangle.branch")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if avatarData != nil {
                        Button("Remove Photo", role: .destructive) { avatarData = nil }
                            .font(.subheadline)
                            .buttonStyle(.borderless)
                            .frame(minHeight: 44)
                    }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
                .listRowInsets(.vertical, 4)
            }

            Section("Name") {
                TextField("Persona name", text: $name)
                    .focused($focusedField, equals: .name)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.next)
                    .onSubmit { focusedField = .prompt }
                    .accessibilityIdentifier("persona.name")
            }

            Section {
                ZStack(alignment: .topLeading) {
                    if prompt.isEmpty {
                        Text("Write in a warm, concise style…")
                            .foregroundStyle(.tertiary)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .accessibilityHidden(true)
                    }
                    TextEditor(text: $prompt)
                        .focused($focusedField, equals: .prompt)
                        .frame(minHeight: 240)
                        .scrollContentBackground(.hidden)
                        .accessibilityLabel("Prompt")
                        .accessibilityIdentifier("persona.prompt")
                }
            } header: {
                Text("Prompt")
            } footer: {
                Text("Describe how the assistant should respond when you use this persona.")
            }
        }
        .tint(.blue)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(source == nil ? "Create" : isFork ? "Create Fork" : "Save", role: .confirm, action: save)
                    .disabled(!canSave)
                    .keyboardShortcut("s", modifiers: .command)
            }
            if focusedField != nil {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focusedField = nil }
                }
            }
        }
        .modifier(AvatarPhotoEditor(selection: $selectedPhoto, data: $avatarData) { focusedField = nil })
        .alert("Couldn’t Complete Action", isPresented: Binding(
            get: { editorError != nil },
            set: { if !$0 { editorError = nil } }
        )) { } message: {
            Text(editorError ?? "Please try again.")
        }
    }

    private func save() {
        guard canSave else { return }
        focusedField = nil
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPrompt = prompt.trimmingCharacters(in: .whitespacesAndNewlines)

        do {
            if let source, !isFork {
                source.name = trimmedName
                source.systemPrompt = trimmedPrompt
                source.avatarData = avatarData
                try modelContext.save()
            } else {
                let persona: PersonaModel
                if let source {
                    persona = PersonaOrganization.fork(
                        of: source,
                        name: trimmedName,
                        systemPrompt: trimmedPrompt,
                        avatarData: avatarData
                    )
                } else {
                    persona = PersonaModel(
                        name: trimmedName,
                        systemPrompt: trimmedPrompt,
                        avatarSystemName: "person.crop.circle.fill",
                        iconColorName: "blue",
                        avatarData: avatarData
                    )
                }
                modelContext.insert(persona)
                try modelContext.save()
                onCreate?(persona)
            }
            dismiss()
        } catch {
            modelContext.rollback()
            editorError = "Your changes are still in the editor. \(error.localizedDescription)"
        }
    }
}
