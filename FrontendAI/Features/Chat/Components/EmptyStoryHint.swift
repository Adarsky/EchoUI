import SwiftUI

struct EmptyStoryHint: View {
    private static let hints = [
        "A little quiet here. Shall we start something exciting?",
        "Nothing here yet. Soon there’ll be a whole story.",
        "Where should our story begin?"
    ]
    @State private var hint = hints.randomElement() ?? hints[0]
    @Environment(\.chatAppearance) private var appearance

    var body: some View {
        Text(hint)
            .font(.title3.weight(.medium))
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
            .frame(maxWidth: 265)
            .padding(18)
            .background {
                if !appearance.wallpaperPath.isEmpty {
                    RoundedRectangle(cornerRadius: 22).fill(.regularMaterial)
                }
            }
            .padding(.horizontal)
            .accessibilityIdentifier("chat.empty")
    }
}
