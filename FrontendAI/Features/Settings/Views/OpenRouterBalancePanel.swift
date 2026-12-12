import SwiftUI

struct OpenRouterBalancePanel: View {
    let state: OpenRouterBalanceState
    let lastUpdated: Date?
    let isRefreshing: Bool
    var refreshRevision = 0
    var load: () async -> Void = {}
    let refresh: () async -> Void

    @State private var isExpanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        Section {
            Button(action: toggleDetails) {
                HStack(spacing: 8) {
                    LabeledContent("OpenRouter balance") {
                        balanceValue
                    }
                    Image(systemName: "chevron.forward")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded ? (layoutDirection == .leftToRight ? 90 : -90) : 0))
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("OpenRouter balance")
            .accessibilityValue(accessibilitySummary)
            .accessibilityIdentifier("settings.balance.disclosure")
            .task { await load() }

            if isExpanded {
                details
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("settings.balance.details")
            }
        }
    }

    @ViewBuilder
    private var balanceValue: some View {
        if state.isLoading || state.snapshot?.balance != nil {
            let balance = state.snapshot?.balance
            let isLow = balance.map { $0 <= 1 } ?? false
            HStack(spacing: 4) {
                if isLow && differentiateWithoutColor {
                    Image(systemName: "exclamationmark.circle")
                }
                counter(for: balance)
            }
            .font(.headline)
            .foregroundStyle(isLow ? Color.red : Color.primary)
        } else {
            Text("—")
                .foregroundStyle(.secondary)
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let credits = state.snapshot?.totalCredits {
                LabeledContent {
                    counter(for: credits)
                        .foregroundStyle(.primary)
                } label: {
                    Text("Credits").foregroundStyle(.secondary)
                }
            }
            if let usage = state.snapshot?.totalUsage {
                LabeledContent {
                    counter(for: usage)
                        .foregroundStyle(.primary)
                } label: {
                    Text("Usage").foregroundStyle(.secondary)
                }
            }
            if let message = state.detailMessage {
                Text(message)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if state.canRefresh {
                HStack {
                    if let lastUpdated {
                        let showsDate = !Calendar.current.isDateInToday(lastUpdated)
                        let updated = lastUpdated.formatted(date: showsDate ? .abbreviated : .omitted, time: .shortened)
                        Text("Updated \(updated)")
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Button {
                        Task { await refresh() }
                    } label: {
                        Text(isRefreshing ? "Checking…" : "Refresh")
                            .fontWeight(.medium)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(isRefreshing)
                }
                .font(.footnote)
            }
        }
        .font(.subheadline)
        .foregroundStyle(.primary)
    }

    private func counter(for value: Double?) -> some View {
        OpenRouterBalanceCounter(value: value, refreshRevision: refreshRevision, isRefreshing: isRefreshing)
    }

    private var accessibilitySummary: Text {
        let disclosure = isExpanded ? Text("Expanded") : Text("Collapsed")
        if let balance = state.snapshot?.balance {
            let amount = Text(balance, format: .currency(code: "USD"))
            return balance <= 1
                ? Text("Low balance, \(amount), \(disclosure)")
                : Text("\(amount), \(disclosure)")
        }
        if state.isLoading {
            return Text("Checking balance, \(disclosure)")
        }
        return Text("Unavailable, \(disclosure)")
    }

    private func toggleDetails() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            isExpanded.toggle()
        }
    }
}
