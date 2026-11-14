import PhotosUI
import SwiftData
import SwiftUI
import UIKit

private struct PersonaPhotoPreview: View {
    let data: Data?
    let systemName: String

    var body: some View {
        Group {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: systemName)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
                    .padding(14)
            }
        }
        .frame(width: 56, height: 56)
        .background(Color(.tertiarySystemFill), in: Circle())
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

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
    @State private var pendingAvatarImage: AvatarEditorDraftImage?
    @State private var isLoadingPhoto = false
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
        _name = State(initialValue: isFork ? source.map { "\($0.name) Fork" } ?? "" : source?.name ?? "")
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
            && !isLoadingPhoto
            && selectedPhoto == nil
    }

    private var title: String {
        if isFork { return "Fork Persona" }
        return source == nil ? "New Persona" : "Edit Persona"
    }

    var body: some View {
        let photoData = avatarData
        let photoSystemName = source?.avatarSystemName ?? "person.crop.circle.fill"
        let photoTitle = avatarData == nil ? "Choose a photo" : "Change photo"
        Form {
            if isFork, let source {
                Section {
                    Label("Fork of \(source.name)", systemImage: "arrow.triangle.branch")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                PhotosPicker(selection: $selectedPhoto, matching: .images) {
                    HStack(spacing: 14) {
                        PersonaPhotoPreview(data: photoData, systemName: photoSystemName)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Photo")
                                .foregroundStyle(.primary)
                            Text(photoTitle)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .frame(minHeight: 64)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(avatarData == nil ? "Choose persona photo" : "Change persona photo")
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
                        Text("Describe how this persona should respond…")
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
                Text("These instructions shape the persona’s replies.")
            }
        }
        .formStyle(.grouped)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(source == nil ? "Create" : isFork ? "Create Fork" : "Save", action: save)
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
        .task(id: selectedPhoto) {
            await loadPhoto()
        }
        .sheet(item: $pendingAvatarImage, onDismiss: cancelPhotoEditing) { draft in
            AvatarImageEditorView(
                image: draft.image,
                onCancel: cancelPhotoEditing,
                onApply: applyPhoto
            )
        }
        .alert("Couldn’t Complete Action", isPresented: Binding(
            get: { editorError != nil },
            set: { if !$0 { editorError = nil } }
        )) { } message: {
            Text(editorError ?? "Please try again.")
        }
    }

    private func loadPhoto() async {
        guard let selectedPhoto else { return }
        isLoadingPhoto = true
        defer { isLoadingPhoto = false }

        do {
            let data = try await selectedPhoto.loadTransferable(type: Data.self)
            try Task.checkCancellation()
            guard let data, let image = UIImage(data: data) else {
                editorError = "Choose another photo and try again."
                self.selectedPhoto = nil
                return
            }
            focusedField = nil
            pendingAvatarImage = AvatarEditorDraftImage(image: image)
        } catch {
            guard !Task.isCancelled else { return }
            editorError = "Choose another photo and try again."
            self.selectedPhoto = nil
        }
    }

    private func cancelPhotoEditing() {
        pendingAvatarImage = nil
        selectedPhoto = nil
    }

    private func applyPhoto(_ image: UIImage) {
        guard let data = image.jpegData(compressionQuality: 0.9) else {
            editorError = "Choose another photo and try again."
            cancelPhotoEditing()
            return
        }
        avatarData = data
        cancelPhotoEditing()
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
