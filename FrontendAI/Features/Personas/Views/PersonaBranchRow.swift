import SwiftUI

struct PersonaBranchRow: View {
    let row: BranchListEntry<PersonaModel>
    let isSelected: Bool
    let onSelect: () -> Void
    let onToggle: () -> Void
    let onEdit: () -> Void
    let onFork: () -> Void
    let onDelete: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var confirmsDeletion = false

    private var persona: PersonaModel { row.item }

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 0))

        VStack(alignment: .leading, spacing: 0) {
            layout {
                Button(action: onSelect) {
                    HStack(spacing: 12) {
                        PersonaAvatar(persona, size: 46)
                            .overlay(alignment: .bottomTrailing) {
                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.body.bold())
                                        .foregroundStyle(.white, .blue)
                                        .padding(1)
                                        .background(.background, in: .circle)
                                }
                            }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(persona.name)
                                .font(.headline)
                                .lineLimit(2)
                            Text(ChatMarkdownPreview.render(persona.systemPrompt))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        .multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .contentShape(.rect)
                }
                .accessibilityLabel(persona.name)
                .accessibilityValue(isSelected ? "Active" : "Inactive")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityHint("Use this persona for new chats")

                HStack(spacing: 0) {
                    Button(action: onFork) {
                        Image(systemName: "arrow.triangle.branch")
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(.rect)
                    }
                    .accessibilityLabel("Fork \(persona.name)")
                    Menu {
                        Button("Edit", systemImage: "pencil", action: onEdit)
                        Button("Delete", systemImage: "trash", role: .destructive) { confirmsDeletion = true }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(.rect)
                    }
                    .accessibilityLabel("More options for \(persona.name)")
                }
                .font(.title3)
                .foregroundStyle(.secondary)
            }

            if row.childCount > 0 {
                let count = "\(row.childCount) \(row.childCount == 1 ? "fork" : "forks")"
                Button(action: onToggle) {
                    HStack(spacing: 6) {
                        Text(count)
                        Image(systemName: "chevron.right")
                            .font(.caption2.bold())
                            .rotationEffect(.degrees(row.isExpanded ? 90 : 0))
                    }
                    .frame(minHeight: 44)
                    .contentShape(.rect)
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.tint)
                .padding(.leading, 58)
                .accessibilityLabel("\(row.isExpanded ? "Collapse" : "Expand") \(count)")
            }
        }
        .buttonStyle(.plain)
        .padding(.leading, CGFloat(min(row.depth, 3)) * 18)
        .confirmationDialog("Delete \(persona.name)?", isPresented: $confirmsDeletion) {
            Button("Delete Persona", role: .destructive, action: onDelete)
        } message: {
            Text(row.childCount == 0 ? "This persona will be removed." : "Its forks will move up one level.")
        }
    }
}
