//
//  ChatBranchUI.swift
//  FrontendAI
//
//  Created by macbook on 18.10.2026.
//

import SwiftUI

struct ChatBranchUI: View {
    let date: Date
    let action: () -> Void

    @Environment(\.isGenerating) private var isGenerating

    var body: some View {
        HStack(spacing: 18) {
            Rectangle()
                .fill(.gray.opacity(0.3))
                .frame(height: 1)
            Button(action: action) {
                Text("Branched • \(formattedDate)")
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .lineLimit(1)
            }
            .glassEffect(.regular.interactive())
            .layoutPriority(1)
            .disabled(isGenerating)
            .accessibilityIdentifier("chat.branch-origin")
            .accessibilityLabel("Branched on \(date.formatted(date: .long, time: .omitted))")
            .accessibilityHint("Opens the original chat")
            Rectangle()
                .fill(.gray.opacity(0.3))
                .frame(height: 1)
        }
        .padding()
    }

    private var formattedDate: String {
        date.formatted(.verbatim(
            "\(day: .twoDigits).\(month: .twoDigits).\(year: .twoDigits)",
            timeZone: .current,
            calendar: .current
        ))
    }
}

#Preview {
    ChatBranchUI(date: .now, action: {})
}
