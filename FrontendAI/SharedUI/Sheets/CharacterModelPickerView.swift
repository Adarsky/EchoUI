import SwiftUI

struct CharacterModelPickerView: View {
    @Binding var selectedModelOverride: String?

    let server: APIServer
    let catalog: CharacterModelCatalog
    var compactChatModel: String?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var searchText = ""
    @State private var manualRefresh: Task<Void, Never>?

    private struct Source: Equatable {
        let serverID: UUID
        let type: APIType
        let baseURL: String
        let tls: TLSPolicy
        let active: Bool
    }

    var body: some View {
        let source = Source(serverID: server.uuid, type: server.type, baseURL: server.baseURL,
                            tls: server.tlsPolicy, active: scenePhase == .active)
        let filteredModels = catalog.visibleIDs(query: normalizedSearchText, defaultModel: normalizedDefaultModel,
                                                override: normalizedOverride)
        List {
            Section("Default") {
                Button(action: useDefaultModel) {
                    modelRow(
                        title: normalizedDefaultModel.isEmpty ? "No server model selected" : normalizedDefaultModel,
                        subtitle: compactChatModel == nil ? "Follow the selected API server" : "Use the chat model",
                        isSelected: normalizedOverride == nil
                    )
                }
                .buttonStyle(.plain)
            }

            if !normalizedSearchText.isEmpty && !filteredModels.contains(where: {
                $0.caseInsensitiveCompare(normalizedSearchText) == .orderedSame
            }) {
                Section("Custom Model ID") {
                    Button(action: useTypedModel) {
                        modelRow(
                            title: normalizedSearchText,
                            subtitle: "Use this exact model ID",
                            isSelected: normalizedOverride == normalizedSearchText
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Section {
                if filteredModels.isEmpty {
                    Text(emptyMessage)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(filteredModels, id: \.self) { model in
                        Button {
                            selectModel(model)
                        } label: {
                            modelRow(
                                title: model,
                                subtitle: model == normalizedDefaultModel
                                    ? (compactChatModel == nil ? "API server default" : "Current chat model") : nil,
                                isSelected: normalizedOverride == model
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("character.model.\(model)")
                    }
                }
            } header: {
                Text("Available Models")
            } footer: {
                if catalog.refreshFailed {
                    Text("Could not refresh models. Pull down to try again or enter an exact model ID.")
                }
            }
        }
        .navigationTitle(compactChatModel == nil ? "Character Model" : "Summary Model")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $searchText, prompt: "Search or enter a model ID")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if catalog.isRefreshing {
                    ProgressView().accessibilityLabel("Refreshing models")
                } else {
                    Button("Refresh models", systemImage: "arrow.clockwise") {
                        manualRefresh = Task { await catalog.refresh(server, automatic: false) }
                    }
                    .accessibilityIdentifier("character.model.refresh")
                }
            }
        }
        .refreshable { await catalog.refresh(server, automatic: false) }
        .task(id: source) {
            guard source.active, !Task.isCancelled else { return }
            if !catalog.open(server) {
                await catalog.refresh(server, automatic: true)
            }
        }
        .onDisappear {
            manualRefresh?.cancel()
            catalog.reset()
        }
    }

    private var normalizedDefaultModel: String {
        (compactChatModel ?? server.selectedModel).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var normalizedOverride: String? {
        guard let selectedModelOverride else { return nil }
        let normalized = selectedModelOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        return normalized.isEmpty ? nil : normalized
    }

    private var normalizedSearchText: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var emptyMessage: String {
        if catalog.isRefreshing { return "Loading models…" }
        if catalog.models.isEmpty { return "No model list is available. Search or enter an exact model ID." }
        return "No matching models. You can use the exact model ID above."
    }

    private func modelRow(
        title: String,
        subtitle: String?,
        isSelected: Bool
    ) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)

                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 12)

            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Color.accentColor)
            }
        }
        .contentShape(Rectangle())
    }

    private func useDefaultModel() {
        selectedModelOverride = nil
        dismiss()
    }

    private func useTypedModel() {
        selectModel(normalizedSearchText)
    }

    private func selectModel(_ model: String) {
        let normalized = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return }
        selectedModelOverride = normalized
        dismiss()
    }
}

#Preview {
    let models = ["anthropic/claude-sonnet-4", "google/gemini-2.5-pro", "openai/gpt-4o-mini"]
    NavigationStack {
        CharacterModelPickerView(
            selectedModelOverride: .constant(nil),
            server: APIServer(name: "Preview", baseURL: "https://example.invalid",
                              selectedModel: "openai/gpt-4o-mini", availableModels: models, type: .openrouter),
            catalog: CharacterModelCatalog { _ in models.map { OpenRouterModel(id: $0) } }
        )
    }
}
