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
    @Environment(ChatBranchMenu.self) private var menu
    @Namespace private var sourceID
    @State private var sourceFrame = CGRect.zero

    var body: some View {
        HStack(spacing: 18) {
            Rectangle()
                .fill(.gray.opacity(0.3))
                .frame(height: 1)
            ZStack {
                if menu.item?.id == sourceID {
                    // Keep the divider's place in the transcript while its surface expands above it.
                    ChatBranchBadge(date: date).hidden()
                } else {
                    Button {
                        menu.item = ChatBranchMenuItem(id: sourceID, frame: sourceFrame, date: date, openChat: action)
                    } label: {
                        ChatBranchBadge(date: date)
                    }
                    .glassEffect(.regular.interactive())
                    .disabled(isGenerating)
                    .accessibilityIdentifier("chat.branch-origin")
                    .accessibilityLabel("Branched on \(date.formatted(date: .long, time: .omitted))")
                    .accessibilityHint("Asks whether to open the original chat")
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                sourceFrame = frame
                if menu.item?.id == sourceID { menu.item?.frame = frame }
            }
            .layoutPriority(1)
            .onDisappear {
                if menu.item?.id == sourceID { menu.item = nil }
            }
            Rectangle()
                .fill(.gray.opacity(0.3))
                .frame(height: 1)
        }
        .padding()
    }
}

struct ChatBranchBadge: View {
    let date: Date

    var body: some View {
        Text("Branched • \(formattedDate)")
            .font(.caption)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .lineLimit(1)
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(ChatBranchMenuHost())
}
