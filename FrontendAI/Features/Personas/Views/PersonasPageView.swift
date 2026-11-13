import SwiftData
import SwiftUI

struct PersonasPageView: View {
    @Query private var personas: [PersonaModel]
    @Environment(\.modelContext) private var modelContext
    @Environment(PersonaManager.self) private var personaManager

    @State private var editorRoute: PersonaEditorRoute?
    @State private var expandedPersonaIDs: Set<UUID> = []
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                Text("Choose a persona for your chats. Fork one to try a different prompt.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            Section("Default") {
                Button {
                    personaManager.selectPersona(nil)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "person.crop.circle")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                            .background(Color(.tertiarySystemFill), in: Circle())
                        VStack(alignment: .leading, spacing: 3) {
                            Text("No persona")
                                .font(.body.weight(.medium))
                                .foregroundStyle(.primary)
                            Text("Use the standard assistant")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if personaManager.activePersonaID == nil {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.tint)
                        }
                    }
                    .frame(minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(personaManager.activePersonaID == nil ? "Active" : "Inactive")
            }

            Section("Personas") {
                if personas.isEmpty {
                    ContentUnavailableView(
                        "No Personas Yet",
                        systemImage: "person.crop.circle.badge.plus",
                        description: Text("Create one to give your chats a custom voice.")
                    )
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
                } else {
                    ForEach(PersonaOrganization.roots(in: personas)) { persona in
                        PersonaBranchRow(
                            persona: persona,
                            allPersonas: personas,
                            activePersonaID: personaManager.activePersonaID,
                            expandedIDs: $expandedPersonaIDs,
                            onSelect: { personaManager.selectPersona($0) },
                            onEdit: { editorRoute = .edit($0.id) },
                            onFork: { editorRoute = .fork($0.id) },
                            onDelete: deletePersona
                        )
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Your Personas")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("New Persona", systemImage: "plus") {
                    editorRoute = .create
                }
            }
        }
        .navigationDestination(item: $editorRoute) { route in
            editor(for: route)
        }
        .alert("Couldn’t Delete Persona", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) { } message: {
            Text(errorMessage ?? "Please try again.")
        }
    }

    @ViewBuilder
    private func editor(for route: PersonaEditorRoute) -> some View {
        switch route {
        case .create:
            CreatePersonaView()
        case let .edit(personaID):
            if let persona = personas.first(where: { $0.id == personaID }) {
                EditPersonaView(persona: persona)
            } else {
                unavailablePersona
            }
        case let .fork(personaID):
            if let persona = personas.first(where: { $0.id == personaID }) {
                PersonaEditorView(source: persona, isFork: true) { _ in
                    expandedPersonaIDs.insert(personaID)
                }
            } else {
                unavailablePersona
            }
        }
    }

    private var unavailablePersona: some View {
        ContentUnavailableView(
            "Persona Unavailable",
            systemImage: "person.crop.circle.badge.questionmark",
            description: Text("This persona is no longer in the local store.")
        )
    }

    private func deletePersona(_ persona: PersonaModel) {
        do {
            try PersonaOrganization.delete(persona, from: personas, in: modelContext)
            if personaManager.activePersonaID == persona.id {
                personaManager.selectPersona(nil)
            }
            expandedPersonaIDs.remove(persona.id)
        } catch {
            modelContext.rollback()
            errorMessage = error.localizedDescription
        }
    }
}

private enum PersonaEditorRoute: Hashable, Identifiable {
    case create
    case edit(UUID)
    case fork(UUID)

    var id: String {
        switch self {
        case .create: "create"
        case let .edit(id): "edit-\(id)"
        case let .fork(id): "fork-\(id)"
        }
    }
}

#Preview {
    NavigationStack {
        PersonasPageView()
    }
    .modelContainer(for: PersonaModel.self, inMemory: true)
    .environment(PersonaManager())
}
