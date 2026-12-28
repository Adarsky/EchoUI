import SwiftUI

extension APIEndpointIdentity.Kind {
    var icon: Image {
        switch self {
        case .openAI: Image(.aiCompanyOpenAI)
        case .openRouter: Image(.aiCompanyOpenRouter)
        case .selfHosted: Image(systemName: "server.rack")
        case .other: Image(systemName: "network")
        }
    }
}

struct ServerProviderPicker: View {
    @Binding var selection: APIType
    let baseURL: String
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        // Match the grouped form's outer mask on both sides of each card.
        let card = RoundedRectangle(cornerRadius: 26, style: .continuous)
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        layout {
            ForEach(APIType.allCases, id: \.self) { type in
                let selected = type == selection
                let kind = APIEndpointIdentity(type: type, baseURL: baseURL).kind
                let custom = selected && !baseURL.isEmpty && (kind == .selfHosted || kind == .other)
                let provider: APIEndpointIdentity.Kind = type == .openai ? .openAI : .openRouter
                let tint = type == .openai ? Color.teal : Color.indigo
                Button {
                    selection = type
                } label: {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            (custom ? kind : provider).icon
                                .resizable().renderingMode(.template).scaledToFit()
                                .frame(width: 27, height: 27)
                                .accessibilityHidden(true)
                            if custom {
                                Text("Compatible")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1).minimumScaleFactor(0.75)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(selected ? tint : Color(.tertiaryLabel))
                                .accessibilityHidden(true)
                        }
                        Text(type.displayName)
                            .font(.headline)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(.primary)
                    .padding(15)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemGroupedBackground), in: card)
                    .overlay {
                        if selected {
                            card.fill(tint.opacity(0.10))
                                .strokeBorder(tint.opacity(0.8), lineWidth: 1.5)
                        }
                    }
                    .contentShape(card)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("api.provider.\(type.rawValue)")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("API format")
    }
}

struct ServerField<Content: View>: View {
    let title: LocalizedStringKey
    let icon: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .frame(width: 24)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        }
    }
}

struct ServerModelLabel: View {
    let selection: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "cpu").foregroundStyle(.secondary).frame(width: 24)
            Text(selection.isEmpty ? "Choose a model" : selection)
                .font(.body.weight(.medium))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.up.chevron.down")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(minHeight: 40)
        .contentShape(.rect)
    }
}
