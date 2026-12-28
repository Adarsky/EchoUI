import SwiftUI

struct ChatAttachmentMenu: View {
    let draft: ChatAttachmentDraft
    let compact: Bool
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .body) private var idealWidth: CGFloat = 280

    var body: some View {
        let layout = compact ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
        layout { actions }
            .labelStyle(ActionLabel(compact: compact))
            .padding(.horizontal, 11)
            .padding(.vertical, compact ? 6 : 13)
            .frame(width: min(compact ? 540 : 320, max(270, idealWidth)))
            .background(Color(.label).opacity(colorScheme == .dark ? 0.065 : 0.015))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("chat.attach.menu")
    }

    @ViewBuilder private var actions: some View {
        if draft.support.photos {
            item("Camera", icon: "camera", picker: .camera)
                .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera))
            item("Photos", icon: "photo", picker: .photos)
        }
        item("Files", icon: "paperclip", picker: .files)
    }

    private func item(_ title: LocalizedStringKey, icon: String, picker: ChatAttachmentDraft.Picker) -> some View {
        Button {
            draft.choose(picker)
        } label: {
            Label {
                Text(title)
            } icon: {
                Image(systemName: icon)
                    .environment(\.symbolVariants, .none)
                    .rotationEffect(.degrees(picker == .files ? -45 : 0))
            }
        }
        .buttonStyle(MenuButtonStyle())
        .accessibilityLabel(title)
    }

    private struct ActionLabel: LabelStyle {
        let compact: Bool
        @ScaledMetric(relativeTo: .body) private var iconSize: CGFloat = 44

        func makeBody(configuration: Configuration) -> some View {
            let layout = compact ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 15))
            let diameter = compact ? 30 : min(60, iconSize)
            layout {
                configuration.icon
                    .font((compact ? Font.subheadline : .body).weight(.medium))
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .frame(width: diameter, height: diameter)
                    .background(Color(.label).opacity(0.10), in: Circle())
                configuration.title
                    .font(compact ? .caption : .body)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, compact ? 2 : 13)
            .padding(.vertical, compact ? 0 : 12)
            .frame(maxWidth: .infinity, minHeight: compact ? 44 : 55, alignment: compact ? .center : .leading)
            .contentShape(.rect)
        }
    }

    private struct MenuButtonStyle: ButtonStyle {
        @Environment(\.isEnabled) private var enabled

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .foregroundStyle(.primary)
                .opacity(enabled ? 1 : 0.5)
                .background(Color(.label).opacity(configuration.isPressed ? 0.095 : 0), in: Capsule())
        }
    }
}
