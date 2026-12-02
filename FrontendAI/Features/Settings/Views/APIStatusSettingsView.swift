import SwiftUI

struct APIStatusSettingsView: View {
    @Binding var selection: String

    var body: some View {
        List {
            Section {
                ForEach(MainPageAPIStatusDisplayStyle.allCases) { style in
                    let isSelected = style == (MainPageAPIStatusDisplayStyle(rawValue: selection) ?? .coloredDot)
                    Button {
                        selection = style.rawValue
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(style.displayName)
                                if style == .hidden {
                                    Text("No subtitle")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                } else {
                                    HomeAPIStatusLabel(style: style, serverName: "Local API", status: .online)
                                }
                            }
                            Spacer(minLength: 0)
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.tint)
                                    .accessibilityHidden(true)
                            }
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("settings.apiStatus.\(style.rawValue)")
                }
            } footer: {
                Text("Choose how the server and its connection status appear below the home title.")
            }
        }
        .navigationTitle("Home API Status")
        .navigationBarTitleDisplayMode(.inline)
    }
}
