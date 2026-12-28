import SwiftUI

extension EnvironmentValues {
    @Entry var chatMarkdownTextColor: Color = .primary
    @Entry var chatUsesSavedMath = false
    @Entry var chatMarkdownFades = false
    @Entry var chatRevealedSpoilers: Set<Int> = []
    @Entry var chatRevealSpoiler: (Int) -> Void = { _ in }
}
