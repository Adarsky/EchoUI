import SwiftUI

enum MainPageAPIStatusDisplayStyle: String, CaseIterable, Identifiable {
    case coloredDot
    case monochromeDot
    case statusSymbols
    case textOnly
    case hidden

    var id: Self { self }

    var displayName: String {
        switch self {
        case .coloredDot: "Colored dot"
        case .monochromeDot: "Monochrome dot"
        case .statusSymbols: "Status symbol"
        case .textOnly: "Text only"
        case .hidden: "Hidden"
        }
    }
}

struct HomeAPIStatusLabel: View {
    let style: MainPageAPIStatusDisplayStyle
    let serverName: String
    let status: APIConnectionStatus
    var isChecking = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if style != .hidden {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol)
                        .imageScale(.small)
                        .foregroundStyle(symbolColor)
                        .symbolEffect(.rotate, isActive: style == .statusSymbols && isChecking && !reduceMotion)
                        .accessibilityHidden(true)
                }
                Text("\(serverName) • \(isChecking ? "Checking" : status.displayName)")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
        }
    }

    private var symbol: String? {
        switch style {
        case .hidden, .textOnly: return nil
        case .coloredDot, .monochromeDot: return "circle.fill"
        case .statusSymbols:
            if isChecking { return "arrow.trianglehead.2.clockwise.rotate.90.icloud.fill" }
            switch status {
            case .online: return "checkmark.icloud.fill"
            case .warning: return "exclamationmark.icloud.fill"
            case .offline: return "icloud.slash.fill"
            }
        }
    }

    private var symbolColor: Color {
        guard style == .coloredDot else { return .primary }
        guard !isChecking else { return .secondary }
        switch status {
        case .online: return .green
        case .warning: return .orange
        case .offline: return .red
        }
    }
}
