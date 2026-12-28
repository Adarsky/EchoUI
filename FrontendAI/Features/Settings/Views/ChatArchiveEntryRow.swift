import SwiftUI

struct ChatArchiveEntryRow: View {
    let names: [String]
    let openArchive: () -> Void
    let hideArchive: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let title = String(localized: "Archive")
        let subtitle = names.isEmpty ? String(localized: "No archived chats") : names.joined(separator: ", ")

        Button(action: openArchive) {
            HStack(spacing: 12) {
                Image(systemName: "archivebox.fill")
                    .font(.title2)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(.white)
                    .frame(width: 50, height: 50)
                    .background(.indigo.gradient, in: .circle)
                    .frame(width: 55)

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if !names.isEmpty {
                    Text(names.count, format: .number)
                        .font(.footnote.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.quaternary, in: .capsule)
                }

                Image(systemName: "chevron.forward")
                    .font(.footnote.bold())
                    .foregroundStyle(.tertiary)
            }
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(subtitle)
        .accessibilityAction(named: Text("Hide Archive"), hideArchive)
        .accessibilityIdentifier("home.archive.row")
        .listRowBackground(Color.indigo.opacity(0.09))
    }
}
