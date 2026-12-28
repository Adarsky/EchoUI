import SwiftUI

struct CurrentTokenUsageBadge: View {
    let usedTokens: Int
    let contextLength: Int?
    var rollOnAppear = true

    @Environment(\.locale) private var locale
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var capacity: Int? {
        guard let contextLength, contextLength > 0 else { return nil }
        return contextLength
    }

    var body: some View {
        let used = max(0, usedTokens)
        let fraction = capacity.map { min(1, Double(used) / Double($0)) } ?? 0
        let title = Text("Current token usage")
        let numbers = HStack(spacing: 5) {
            RollingNumberText(value: used, rollOnAppear: rollOnAppear && used > 0) { $0.formatted(.number.locale(locale)) }
            if let capacity {
                Text("/").foregroundStyle(.secondary)
                RollingNumberText(value: capacity, rollOnAppear: rollOnAppear) { $0.formatted(.number.locale(locale)) }
            } else {
                Text("tokens")
            }
        }
        .fontWeight(.bold)
        .compositingGroup()
        .minimumScaleFactor(0.5)

        ViewThatFits(in: .horizontal) {
            HStack {
                title
                Spacer(minLength: 10)
                numbers
            }
            VStack(alignment: .leading, spacing: 6) {
                title
                numbers
            }
        }
        .font(.subheadline.weight(.semibold))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background {
            TokenUsageLiquid(fraction: fraction)
                .animation(reduceMotion || scenePhase != .active ? nil : .smooth(duration: 0.55), value: fraction)
        }
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(.rect(cornerRadius: TokenUsageWave.cornerRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Current token usage")
        .accessibilityValue(
            capacity.map { Text("\(used) of \($0) tokens") } ?? Text("\(used) tokens, context limit unavailable")
        )
    }
}

#Preview {
    @Previewable @State var used = 54_250.0

    VStack(spacing: 20) {
        CurrentTokenUsageBadge(usedTokens: Int(used), contextLength: 128_000)
        Slider(value: $used, in: 0...140_000, step: 250)
        CurrentTokenUsageBadge(usedTokens: 24_556, contextLength: 1_048_576)
        CurrentTokenUsageBadge(usedTokens: 125_480, contextLength: 128_000)
            .environment(\.colorScheme, .dark)
        CurrentTokenUsageBadge(usedTokens: 4_096, contextLength: nil)
    }
    .padding()
    .background(Color(.systemGroupedBackground))
}
