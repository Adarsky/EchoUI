import SwiftUI

struct PersonaBranchRow: View {
    let persona: PersonaModel
    let allPersonas: [PersonaModel]
    let activePersonaID: UUID?
    @Binding var expandedIDs: Set<UUID>
    let onSelect: (PersonaModel) -> Void
    let onEdit: (PersonaModel) -> Void
    let onFork: (PersonaModel) -> Void
    let onDelete: (PersonaModel) -> Void
    var depth = 0
    var ancestorIDs: Set<UUID> = []

    @State private var confirmsDeletion = false

    private var children: [PersonaModel] {
        PersonaOrganization.children(of: persona.id, in: allPersonas)
            .filter { !ancestorIDs.contains($0.id) }
    }

    private var isExpanded: Bool {
        expandedIDs.contains(persona.id)
    }

    private var leadingInset: CGFloat {
        CGFloat(min(depth, 3)) * 16
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                selectionButton

                HStack(spacing: 16) {
                    if !children.isEmpty {
                        Button {
                            if isExpanded {
                                expandedIDs.remove(persona.id)
                            } else {
                                expandedIDs.insert(persona.id)
                            }
                        } label: {
                            Label(
                                "\(children.count) \(children.count == 1 ? "fork" : "forks")",
                                systemImage: isExpanded ? "chevron.down" : "chevron.right"
                            )
                        }
                        .frame(minHeight: 44)
                        .accessibilityLabel("\(isExpanded ? "Collapse" : "Expand") \(children.count) \(children.count == 1 ? "fork" : "forks")")
                        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
                    }

                    Spacer(minLength: 0)

                    Button("Fork", systemImage: "arrow.triangle.branch") {
                        onFork(persona)
                    }
                    .frame(minHeight: 44)
                    .accessibilityLabel("Fork \(persona.name)")

                    Menu("More options", systemImage: "ellipsis") {
                        Button("Edit", systemImage: "pencil") {
                            onEdit(persona)
                        }
                        Button("Delete", systemImage: "trash", role: .destructive) {
                            confirmsDeletion = true
                        }
                    }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityLabel("More options for \(persona.name)")
                }
                .font(.subheadline.weight(.medium))
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
            }
            .padding(.leading, 16 + leadingInset)
            .padding(.trailing, 16)
            .padding(.vertical, 8)

            if isExpanded {
                ForEach(children) { child in
                    Divider()
                        .padding(.leading, 72 + leadingInset)
                    PersonaBranchRow(
                        persona: child,
                        allPersonas: allPersonas,
                        activePersonaID: activePersonaID,
                        expandedIDs: $expandedIDs,
                        onSelect: onSelect,
                        onEdit: onEdit,
                        onFork: onFork,
                        onDelete: onDelete,
                        depth: depth + 1,
                        ancestorIDs: ancestorIDs.union([persona.id])
                    )
                }
            }
        }
        .confirmationDialog("Delete \(persona.name)?", isPresented: $confirmsDeletion) {
            Button("Delete Persona", role: .destructive) {
                onDelete(persona)
            }
        } message: {
            Text(children.isEmpty
                 ? "This persona will be removed."
                 : "Its forks will move up one level.")
        }
    }

    private var selectionButton: some View {
        Button {
            onSelect(persona)
        } label: {
            HStack(spacing: 12) {
                avatar
                VStack(alignment: .leading, spacing: 3) {
                    Text(persona.name)
                        .font(.body.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(persona.systemPrompt)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 6)
                if activePersonaID == persona.id {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(persona.name)
        .accessibilityValue(activePersonaID == persona.id ? "Active" : "Inactive")
        .accessibilityHint("Use this persona for new chats")
    }

    private var avatar: some View {
        Group {
            if let data = persona.avatarData, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: persona.avatarSystemName)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.secondary)
                    .padding(10)
            }
        }
        .frame(width: 44, height: 44)
        .background(Color(.tertiarySystemFill), in: Circle())
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}
