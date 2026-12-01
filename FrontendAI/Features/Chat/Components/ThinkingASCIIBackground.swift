import SwiftUI

struct ThinkingASCIIBackground: View {
    let startedAt: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var flight: Int?

    private struct Motif {
        let art: String
        let origin: UnitPoint
        let drift: CGSize
        let tint: Color
    }

    private static let motifs = [
        Motif(art: ".  .-*", origin: .init(x: 0.58, y: 0.83), drift: .init(width: 0.33, height: -0.21), tint: .indigo),
        Motif(art: "[=o=]", origin: .init(x: 0.86, y: 0.51), drift: .init(width: -0.31, height: 0.15), tint: .teal),
        Motif(art: "  +\n*   .", origin: .init(x: 0.19, y: 0.82), drift: .init(width: 0.28, height: -0.13), tint: .purple),
        Motif(art: "<~>", origin: .init(x: 0.65, y: 0.72), drift: .init(width: 0.26, height: -0.25), tint: .teal),
        Motif(art: "*  .  +", origin: .init(x: 0.44, y: 0.61), drift: .init(width: -0.31, height: 0.17), tint: .indigo)
    ]
    private static let interval = 5.2
    private static let duration = 3.1

    var body: some View {
        if !reduceMotion && scenePhase == .active {
            GeometryReader { geometry in
                if let flight {
                    let motif = Self.motifs[flight % Self.motifs.count]
                    TimelineView(.animation(minimumInterval: 1.0 / 24)) { tick in
                        let age = tick.date.timeIntervalSince(launch(of: flight))
                        let progress = min(1, max(0, age / Self.duration))
                        let arc = sin(.pi * progress)
                        Text(verbatim: motif.art)
                            .font(.system(size: 16, weight: .semibold, design: .monospaced))
                            .fixedSize()
                            .foregroundStyle(motif.tint)
                            .opacity(0.43 * min(1, min(progress, 1 - progress) * 5))
                            .rotationEffect(.degrees((progress - 0.5) * 18))
                            .position(
                                x: geometry.size.width * (motif.origin.x + motif.drift.width * progress),
                                y: geometry.size.height * (motif.origin.y + motif.drift.height * progress) - 12 * arc
                            )
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: startedAt) { await playFlights() }
        }
    }

    private func launch(of index: Int) -> Date {
        startedAt.addingTimeInterval(Double(index) * Self.interval + 0.6)
    }

    private func playFlights() async {
        var index = max(0, Int(Date.now.timeIntervalSince(startedAt) / Self.interval))
        do {
            while !Task.isCancelled {
                let launchDate = launch(of: index)
                let end = launchDate.addingTimeInterval(Self.duration)
                if end > .now {
                    try await Task.sleep(for: .seconds(max(0, launchDate.timeIntervalSinceNow)))
                    flight = index
                    try await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
                }
                flight = nil
                index += 1
            }
        } catch {
            return
        }
    }
}
