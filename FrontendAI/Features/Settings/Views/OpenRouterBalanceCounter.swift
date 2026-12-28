import SwiftUI

struct OpenRouterBalanceCounter: View {
    let value: Double?
    let refreshRevision: Int
    let isRefreshing: Bool

    @Environment(\.locale) private var locale

    var body: some View {
        RollingNumberText(
            value: value,
            refreshRevision: refreshRevision,
            isRefreshing: isRefreshing,
            canAnimate: value?.isFinite == true
        ) { amount in
            amount.formatted(.currency(code: "USD").locale(locale))
        }
    }
}
