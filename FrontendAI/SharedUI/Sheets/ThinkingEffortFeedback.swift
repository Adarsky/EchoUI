import SwiftUI

/// Separate user input from model loads, restored defaults, and other programmatic changes.
struct ThinkingEffortFeedback: Equatable {
    private var sequence = 0
    private var effort = APIThinkingEffort.automatic

    mutating func play(_ value: APIThinkingEffort) {
        effort = value
        sequence &+= 1
    }

    var springStrength: Double {
        switch effort {
        case .high: 0.72
        case .xhigh: 0.86
        case .max: 1
        default: 0
        }
    }

    var impact: SensoryFeedback {
        .impact(flexibility: .rigid, intensity: max(0.52, springStrength))
    }
}

extension Binding where Value == APIThinkingEffort {
    func withEffortFeedback(_ feedback: Binding<ThinkingEffortFeedback>) -> Self {
        Binding(
            get: { wrappedValue },
            set: { value, transaction in
                guard value != wrappedValue else { return }
                self.transaction(transaction).wrappedValue = value
                feedback.wrappedValue.play(value)
            }
        )
    }
}
