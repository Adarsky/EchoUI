import SwiftUI

struct ChatArchivePullIndicator: View {
    // Read progress here so dragging doesn't rebuild the home page and its chat list.
    @Binding var pull: ChatArchivePullState

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .subheadline) private var iconSize = 23

    var body: some View {
        if pull.distance > 0 {
            indicator
                .frame(height: verticalSizeClass == .compact ? 44 : 104)
                .offset(y: reduceMotion ? 0 : min(80, pull.distance / 2))
                .opacity(min(1, pull.progress * 2))
                .transition(.opacity)
        }
    }

    private var title: LocalizedStringKey {
        if dynamicTypeSize.isAccessibilitySize {
            return pull.isReady ? "Release" : "Pull for archive"
        }
        return pull.isReady ? "Release to show archive" : "Pull down to show archive"
    }

    private var indicator: some View {
        HStack(spacing: 7) {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 2)
                Circle()
                    .trim(from: 0, to: pull.progress)
                    .stroke(.gray, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if pull.isReady {
                    Circle().fill(.gray)
                }
                Image(systemName: pull.isReady ? "checkmark" : "arrow.down")
                    .font(.caption.bold())
                    .foregroundStyle(pull.isReady ? Color.white : .primary)
                    .contentTransition(.symbolEffect(.replace.magic(fallback: .downUp.byLayer), options: .nonRepeating))
                    .frame(width: iconSize, height: iconSize)
                    .clipShape(.circle)
            }
            .frame(width: iconSize, height: iconSize)
            .accessibilityHidden(true)

            Text(title)
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.identity)
        }
        .padding([.leading, .vertical], 7)
        .padding(.trailing, 12)
        .background(.regularMaterial, in: .capsule)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: pull.isReady)
    }
}
