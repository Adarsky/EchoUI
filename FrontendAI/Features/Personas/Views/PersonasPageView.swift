import SwiftData
import SwiftUI

struct PersonasPageView: View {
    @Query private var personas: [PersonaModel]
    @Environment(\.modelContext) private var modelContext
    @Environment(PersonaManager.self) private var personaManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editorRoute: PersonaEditorRoute?
    @State private var expandedPersonaIDs: Set<UUID> = []
    @State private var errorMessage: String?

    var body: some View {
        let current = personaManager.activePersona(from: personas)
        List {
            Section {
                VStack(spacing: 5) {
                    PersonaAvatar(current, size: 88)
                        .padding(.bottom, 6)
                    Text(current?.name ?? "Standard Assistant")
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    Text("Default for chats")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .listRowBackground(Color.clear)
                .listRowInsets(.vertical, 4)
            }

            Section {
                Button {
                    select(nil)
                } label: {
                    CharacterPersonaMenuRow(persona: nil, title: "No persona", isSelected: current == nil)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("No persona")
                .accessibilityValue(current == nil ? "Active" : "Inactive")
            }

            Section {
                if personas.isEmpty {
                    ContentUnavailableView {
                        Label("No Personas Yet", systemImage: "person.crop.circle.badge.plus")
                    } description: {
                        Text("Create a persona to set the tone of your chats.")
                    } actions: {
                        Button("Create Persona") { editorRoute = .create }
                            .buttonStyle(.borderedProminent)
                    }
                }
                ForEach(PersonaOrganization.rows(in: personas, expanded: expandedPersonaIDs)) { row in
                    PersonaBranchRow(
                        row: row, isSelected: current?.id == row.id,
                        onSelect: { select(row.item) },
                        onToggle: {
                            withAnimation(reduceMotion ? nil : .snappy) {
                                expandedPersonaIDs.formSymmetricDifference([row.id])
                            }
                        },
                        onEdit: { editorRoute = .edit(row.id) },
                        onFork: { editorRoute = .fork(row.id) },
                        onDelete: { deletePersona(row.item) }
                    )
                    .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 8))
                }
            } header: {
                if !personas.isEmpty { Text("Library") }
            } footer: {
                if !personas.isEmpty {
                    Text("Tap a persona to set your default. Fork one to try a different prompt.")
                }
            }
        }
        .listStyle(.insetGrouped)
        .tint(.blue)
        .navigationTitle("Your Personas")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.selection, trigger: current?.id)
        .onAppear {
            var parent = current?.parentPersonaID
            while let id = parent, expandedPersonaIDs.insert(id).inserted {
                parent = personas.first { $0.id == id }?.parentPersonaID
            }
        }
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

    private func select(_ persona: PersonaModel?) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.2)) {
            personaManager.selectPersona(persona)
        }
    }

    @ViewBuilder
    private func editor(for route: PersonaEditorRoute) -> some View {
        switch route {
        case .create:
            PersonaEditorView()
        case let .edit(personaID):
            if let persona = personas.first(where: { $0.id == personaID }) {
                PersonaEditorView(source: persona)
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
        let id = persona.id
        do {
            try PersonaOrganization.delete(persona, from: personas, in: modelContext)
            if personaManager.activePersonaID == id {
                personaManager.selectPersona(nil)
            }
            expandedPersonaIDs.remove(id)
        } catch {
            modelContext.rollback()
            errorMessage = error.localizedDescription
        }
    }
}

private enum PersonaEditorRoute: Hashable {
    case create
    case edit(UUID)
    case fork(UUID)
}

#Preview {
    NavigationStack {
        PersonasPageView()
    }
    .modelContainer(for: PersonaModel.self, inMemory: true)
    .environment(PersonaManager())
}
