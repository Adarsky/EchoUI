#if DEBUG
import Network
import SwiftData
import SwiftUI

struct BranchingChatUITestHost: View {
    @StateObject private var apiManager = APIManager()
    @State private var personaManager = PersonaManager()

    // Retain the seeded store when SwiftUI rebuilds the host after the test server starts.
    private static let fixture: (container: ModelContainer, bot: BotModel, server: BranchPreviewReplyServer?) = {
        let container = StoreSchema.previewContainer()
        let bot = BotModel(
            name: "Branch preview", subtitle: "", date: "Today", avatarSystemName: "bubble.left",
            iconColorName: "blue", isPinned: false, greeting: "Welcome to the chat."
        )
        if ProcessInfo.processInfo.arguments.contains("--chat-header-avatar") {
            bot.name = "Alexandra Winterbourne"
            bot.avatarData = UIImage(resource: .appIconPreview).pngData()
        }
        container.mainContext.insert(bot)
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--legacy-character-theme") {
            bot.name = "Mira"
            var old = ChatAppearanceSnapshot.defaultValue
            old.userBubbleRed = 0.81
            old.userBubbleGreen = 0.24
            old.userBubbleBlue = 0.45
            old.userMessageBubbleWidthRatio = 0.95
            old.userMessageBubbleCornerRadius = 18
            old.botMessageBubbleWidthRatio = 1
            old.botMessageBubbleCornerRadius = 24
            UserDefaults.standard.removeObject(forKey: ChatAppearanceStorageKeys.migratedCharacterThemes)
            ChatAppearanceStore.save(old, to: .bot, botID: bot.id, chatID: nil)
        }
        #endif
        let usesOldHistory = ProcessInfo.processInfo.arguments.contains("--chat-old-branch")
        let historyDate = usesOldHistory ? Date(timeIntervalSince1970: 1_754_006_400) : .now
        var messages = [
            ChatMessageEntity(text: bot.greeting, isUser: false, index: 0, isGreeting: usesOldHistory ? nil : true),
            ChatMessageEntity(text: "Take the left path.", isUser: true, index: 1),
        ]
        if usesOldHistory {
            messages += (2...12).map { index in
                ChatMessageEntity(text: "Earlier message \(index).", isUser: true, index: index)
            }
            messages.append(ChatMessageEntity(text: "The river leads north.", isUser: false, index: messages.count))
            messages.append(ChatMessageEntity(text: "Should we turn back?", isUser: true, index: messages.count))
        }
        let fork = ChatMessageEntity(text: "The road splits here.", isUser: false, index: messages.count)
        messages.append(fork)
        messages.append(ChatMessageEntity(text: "Only in the original chat.", isUser: true, index: messages.count))
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("--generation-dots") {
            bot.name = "Mira"
            bot.avatarSystemName = "moon.stars.fill"
            messages.first?.text = "The road forks at the old mill."
            fork.text = "You reach the river at dusk."
            messages.last?.text = "Is it safe to cross?"
            var style = ChatAppearanceSnapshot.defaultValue
            if ProcessInfo.processInfo.arguments.contains("--transparent-reply") {
                fork.text = """
                **Across the river**

                - Red lanterns line the bank.
                - A wooden bridge disappears into the mist.
                - The lights are still moving.

                Follow the lanterns.
                """
                style.userBubbleTransparent = true
                style.botMessageBubbleWidthRatio = 1
                style.botMessageFullWidth = ProcessInfo.processInfo.arguments.contains("--full-width-reply")
                style.botBubbleTransparent = !style.botMessageFullWidth
            }
            if ProcessInfo.processInfo.arguments.contains("--generation-wallpaper"),
               let path = ChatWallpaperStore.saveImage(UIImage(resource: .momentHarbor)) {
                style.wallpaperPath = path
                style.wallpaperTintOpacity = 0.53
            }
            if style != .defaultValue {
                ChatAppearanceStore.save(style, to: .bot, botID: bot.id, chatID: nil)
            }
        }
        #endif
        if ProcessInfo.processInfo.arguments.contains("--chat-reopened-story") {
            if ProcessInfo.processInfo.arguments.contains("--chat-long-history") {
                for index in 0..<80 {
                    messages.append(ChatMessageEntity(text: "Earlier turn \(index).", isUser: index.isMultiple(of: 2),
                                                      index: messages.count))
                }
            }
            let story = String(repeating: "The clockmaker walked through the village. ", count: 16)
            let reply = "I’m glad you liked the story. We can follow the clockmaker back home or see what happens on the next trip to the mountains. Which path sounds good?"
            messages.append(ChatMessageEntity(text: story, isUser: false, index: messages.count))
            messages.append(ChatMessageEntity(text: "Cool!", isUser: true, index: messages.count))
            messages.append(ChatMessageEntity(text: reply, isUser: false, index: messages.count))
            var appearance = ChatAppearanceSnapshot.global()
            appearance.botMessageBubbleWidthRatio = 1
            appearance.botBubbleTransparent = true
            let chatID = ChatAppearanceStore.chatID(botID: bot.id, firstMessageID: messages.first?.id)
            ChatAppearanceStore.save(appearance, to: .chat, botID: bot.id, chatID: chatID, bumpRevision: false)
        }
        let parent = ChatHistory(messages: messages, date: historyDate, bot: bot)
        container.mainContext.insert(parent)
        var selected = parent
        if usesOldHistory || ProcessInfo.processInfo.arguments.contains("--chat-existing-branch") {
            let branch = ChatHistoryPersistence.createBranch(
                from: parent, throughMessageID: fork.id, context: container.mainContext
            )!
            if !usesOldHistory {
                branch.messages.append(ChatMessageEntity(text: "Only in this branch.", isUser: true, index: 3))
            }
            selected = branch
        }
        try! container.mainContext.save()
        UserDefaults.standard.set(selected.selectionIdentifier,
                                  forKey: "lastOpenedChatHistory.\(bot.id.uuidString.lowercased())")
        let needsReplyServer = usesOldHistory || ProcessInfo.processInfo.arguments.contains("--chat-pending-reply")
        return (container, bot, needsReplyServer ? try? BranchPreviewReplyServer() : nil)
    }()

    var body: some View {
        Group {
            if ProcessInfo.processInfo.arguments.contains("--chat-from-home") {
                MainPage()
            } else {
                NavigationStack {
                    if ProcessInfo.processInfo.arguments.contains("--chat-reopened-story") {
                        NavigationLink("Open chat") { ChatView(bot: Self.fixture.bot) }
                    } else {
                        ChatView(bot: Self.fixture.bot)
                    }
                }
            }
        }
        .modelContainer(Self.fixture.container)
        .environmentObject(apiManager)
        .environment(personaManager)
        .task {
            guard let port = await Self.fixture.server?.start() else { return }
            apiManager.selectedServer = APIServer(name: "Branch test", baseURL: "http://127.0.0.1:\(port)",
                                                  selectedModel: "fixture", type: .openai)
        }
    }
}

/// Serves a delayed OpenAI-compatible response over loopback for the production chat flow.
private final class BranchPreviewReplyServer: Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "BranchPreviewReplyServer")

    init() throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
    }

    func start() async -> UInt16? {
        await withCheckedContinuation { continuation in
            listener.stateUpdateHandler = { [listener] state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    continuation.resume(returning: listener.port?.rawValue)
                case .failed, .cancelled:
                    listener.stateUpdateHandler = nil
                    continuation.resume(returning: nil)
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [queue] connection in
                connection.start(queue: queue)
                connection.receive(minimumIncompleteLength: 1, maximumLength: 64_000) { _, _, _, error in
                    guard error == nil else { connection.cancel(); return }
                    Self.respond(on: connection, queue: queue)
                }
            }
            listener.start(queue: queue)
        }
    }

    deinit { listener.cancel() }

    private static func respond(on connection: NWConnection, queue: DispatchQueue) {
        let events = [makeEvent("<think>Checking the route."),
                      makeEvent("</think>The river is clear."),
                      makeEvent(" Go."),
                      "data: [DONE]\r\n\r\n"]
        let contentLength = events.reduce(0) { $0 + $1.utf8.count }
        let headers = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nContent-Length: \(contentLength)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(headers.utf8), completion: .contentProcessed { _ in })
        for (index, event) in events.enumerated() {
            queue.asyncAfter(deadline: .now() + 0.5 + Double(index) * 2) {
                connection.send(content: Data(event.utf8), completion: .contentProcessed { error in
                    if error != nil || index == events.count - 1 { connection.cancel() }
                })
            }
        }
    }

    private static func makeEvent(_ content: String) -> String {
        "data: {\"choices\":[{\"index\":0,\"delta\":{\"content\":\"\(content)\"},\"finish_reason\":null}]}\r\n\r\n"
    }
}
#endif
