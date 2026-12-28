import SwiftUI
import SwiftData

struct SettingsSheetView: View {
    @Binding var isPresented: Bool
    @Binding var apiStatusDisplayStyle: String
    var navName: String = "Settings"

    var body: some View {
        NavigationStack {
            SettingsPageView(
                apiStatusDisplayStyle: $apiStatusDisplayStyle,
                navName: navName
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
        }
    }
}

struct SettingsPageView: View {
    @Binding var apiStatusDisplayStyle: String
    @EnvironmentObject private var apiManager: APIManager

    @AppStorage("selectedServerUUID") private var selectedServerUUID: String = ""
    @AppStorage("openRouterBalancePingEnabled") private var openRouterBalancePingEnabled = true
    @AppStorage("showSavedMoments") private var showSavedMoments = true
    @Query private var servers: [APIServer]

    var navName: String = "Settings"

    var body: some View {
        List {
            if openRouterBalancePingEnabled {
                if let server = selectedOpenRouterServer {
                    let record = apiManager.balanceCache.record(
                        serverID: server.uuid, baseURL: server.baseURL,
                        apiKey: server.apiKey ?? "", tlsPolicy: server.tlsPolicy
                    )
                    OpenRouterSettingsBalanceRow(server: server, cache: apiManager.balanceCache, record: record)
                        .id(ObjectIdentifier(record))
                } else {
                    OpenRouterBalancePanel(state: .noActiveOpenRouter, lastUpdated: nil, isRefreshing: false, refresh: {})
                }
            }
            Section(header: Text("Customization")) {
                NavigationLink(destination: ChatAppearanceSettingsView()) {
                    Label("Chat Appearance", systemImage: "paintpalette")
                }
                NavigationLink(destination: FoldersSettingsSheet()) {
                    Label("Chat Folders", systemImage: "folder")
                }
                NavigationLink {
                    APIStatusSettingsView(selection: $apiStatusDisplayStyle)
                } label: {
                    Label("Home API Status", systemImage: "network")
                }
                MarkdownInstructionsToggle()
                Toggle(isOn: $showSavedMoments) {
                    Label("Moments on Home", systemImage: "bookmark")
                }
            }

            Section(header: Text("Connection configuration")) {
                NavigationLink(destination: APIManagerView(selectedServer: .constant(nil)).environmentObject(apiManager)) {
                    Label("Manage API Servers", systemImage: "server.rack")
                }
            }
            Section(header: Text("Backup and recovery")) {
                NavigationLink(destination: LocalDataRecoveryView()) {
                    Label("Local data backup", systemImage: "externaldrive.badge.timemachine")
                }
            }
            Section(header: Text("Data and storage")) {
                NavigationLink(destination: CacheView()) {
                    Label("Storage usage", systemImage: "chart.pie")
                }

                NavigationLink(destination: DataNetworkManagerView()) {
                    Label("Data usage", systemImage: "chart.bar")
                }
                NavigationLink(destination: TokenUsageView()) {
                    Label("Token usage", systemImage: "t.square")
                }
                NavigationLink(destination: StatsView()) {
                    Label("Characters statistics", systemImage: "crown")
                }
            }
            Section(header: Text("Developer settings")) {
                NavigationLink(destination: DeveloperSettingsView()) {
                    Label("Call settings", systemImage: "hammer")
                }
            }
            Section {
                Toggle("OpenRouter balance", isOn: $openRouterBalancePingEnabled)
            } footer: {
                Text("Settings reuses the last balance for five minutes. Open the balance row to refresh sooner.")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .navigationTitle(navName)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var selectedServer: APIServer? {
        guard let selectedUUID = UUID(uuidString: selectedServerUUID) else { return nil }
        return servers.first(where: { $0.uuid == selectedUUID })
    }

    private var selectedOpenRouterServer: APIServer? {
        guard let selectedServer, selectedServer.type == .openrouter else { return nil }
        return selectedServer
    }
}

private struct SettingsSheetViewPreviewHost: View {
    @State private var isPresented = true
    @State private var privateChatAccess = PrivateChatAccess()
    @State private var apiStatusDisplayStyle = MainPageAPIStatusDisplayStyle.coloredDot.rawValue
    var navName: String = "Settings"

    var body: some View {
        SettingsSheetView(
            isPresented: $isPresented,
            apiStatusDisplayStyle: $apiStatusDisplayStyle,
            navName: navName
        )
        .environment(privateChatAccess)
    }
}

#Preview {
    SettingsSheetViewPreviewHost()
        .environmentObject(APIManager())
        .modelContainer(settingsPreviewModelContainer)
}

#Preview("Custom Nav Name") {
    SettingsSheetViewPreviewHost(navName: "App Settings")
        .environmentObject(APIManager())
        .environment(\.locale, .init(identifier: "en"))
        .modelContainer(settingsPreviewModelContainer)
}

@MainActor
private let settingsPreviewModelContainer: ModelContainer = {
    let schema = Schema([
        APIServer.self,
        BotModel.self,
        ChatHistory.self,
        ChatFolder.self,
        ChatMessageEntity.self
    ])
    let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
    let container = try! ModelContainer(for: schema, configurations: [config])
    let context = container.mainContext

    context.insert(
        APIServer(
            name: "OpenRouter Preview",
            baseURL: "https://openrouter.ai",
            selectedModel: "openai/gpt-4o-mini",
            type: .openrouter,
            apiKey: "sk-preview"
        )
    )
    try? context.save()

    return container
}()
