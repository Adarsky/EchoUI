import SwiftUI

struct OpenRouterBalanceCounter: View {
    let value: Double?
    let refreshRevision: Int
    let isRefreshing: Bool

    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spin: Spin?

    private struct Update: Equatable {
        let value: Double?
        let revision: Int
        let isRefreshing: Bool
    }

    private struct Spin {
        let started: Date
        let original: String
        var response: Date?
    }

    var body: some View {
        let update = Update(value: value, revision: refreshRevision, isRefreshing: isRefreshing)
        display
            .onChange(of: update, initial: true) { previous, current in
                guard !reduceMotion, current.value?.isFinite == true else {
                    spin = nil
                    return
                }
                let now = Date.now
                if previous.revision != current.revision ||
                    (spin == nil && (current.isRefreshing || previous.value != current.value)) {
                    spin = Spin(started: now, original: formatted(previous.value ?? 0),
                                response: current.isRefreshing ? nil : now)
                } else if previous.isRefreshing && !current.isRefreshing {
                    spin?.response = now
                }
            }
            .onChange(of: reduceMotion) {
                if reduceMotion { spin = nil }
            }
    }

    @ViewBuilder
    private var display: some View {
        if let value {
            let amount = formatted(value)
            Text(verbatim: amount)
                .opacity(spin == nil || reduceMotion ? 1 : 0)
                .overlay {
                    if let spin, !reduceMotion {
                        rollingAmount(amount, spin: spin)
                            .accessibilityHidden(true)
                    }
                }
                .monospacedDigit()
                .lineLimit(1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: amount))
        } else {
            ProgressView().tint(.secondary)
        }
    }

    private func formatted(_ amount: Double) -> String {
        amount.formatted(.currency(code: "USD").locale(locale))
    }

    private func rollingAmount(_ amount: String, spin: Spin) -> some View {
        let face = OpenRouterBalanceReels(
            amount: amount, original: spin.original,
            responseDelay: spin.response?.timeIntervalSince(spin.started)
        )
        let stop = face.duration.map { spin.started.addingTimeInterval($0) }
        return GeometryReader { geometry in
            TimelineView(.animation(minimumInterval: 1.0 / 60)) { context in
                ZStack {
                    Text(face.stationary)
                    ForEach(face.columns.indices, id: \.self) { index in
                        let column = face.columns[index]
                        let position = column.position(at: context.date.timeIntervalSince(spin.started))
                        let step = Int(floor(position))
                        let fraction = position - Double(step)
                        Text(column.glyphs[step % 10])
                            .offset(y: -fraction * geometry.size.height)
                        if fraction > 0 {
                            Text(column.glyphs[(step + 1) % 10])
                                .offset(y: (1 - fraction) * geometry.size.height)
                        }
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
            }
        }
        .task(id: stop) {
            guard let stop else { return }
            do {
                try await Task.sleep(for: .seconds(max(0, stop.timeIntervalSinceNow)))
                if !Task.isCancelled { self.spin = nil }
            } catch {
                return
            }
        }
    }
}
