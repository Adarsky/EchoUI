//
//  LoadScreen.swift
//  FrontendAI
//
//  Created by macbook on 04.09.2026.
//

import SwiftUI

struct LoadScreen: View {
    var isWaitingForUnlock = false

    var body: some View {
        Image(.launchMark)
            .resizable()
            .scaledToFit()
            .foregroundStyle(.primary)
            .frame(width: 112, height: 112)
            .accessibilityLabel("Echo UI")
            .accessibilityValue(isWaitingForUnlock ? Text("Waiting for unlock") : Text("Opening chats…"))
            .accessibilityIdentifier("launch.logo")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(uiColor: .systemBackground))
            .ignoresSafeArea()
            .safeAreaInset(edge: .bottom) {
                if isWaitingForUnlock {
                    Label("Unlock to open chats", systemImage: "lock")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding()
                }
            }
    }
}

#Preview {
    LoadScreen()
}
