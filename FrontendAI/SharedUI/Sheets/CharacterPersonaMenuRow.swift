import SwiftUI

struct CharacterPersonaMenuRow: View {
    let persona: PersonaModel?
    let title: String
    var subtitle: String? = nil
    var isSelected = false

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let persona, persona.avatarData != nil {
                    persona.avatarImage
                        .resizable()
                        .scaledToFill()
                } else if let persona {
                    Image(systemName: persona.avatarSystemName)
                        .resizable()
                        .scaledToFit()
                        .padding(9)
                        .foregroundStyle(.secondary)
                } else {
                    Image(systemName: "person.crop.circle")
                        .resizable()
                        .scaledToFit()
                        .padding(6)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 42, height: 42)
            .background(.quaternary, in: .circle)
            .clipShape(.circle)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 4)
            if isSelected {
                Image(systemName: "checkmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
