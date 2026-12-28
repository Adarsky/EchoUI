#if DEBUG
import SwiftUI
import SwiftData

@MainActor
private final class StoryFixture: APIManager {
    let container = StoreSchema.previewContainer()
    let defaults = UserDefaults(suiteName: "EchoStoryTests")!

    override func ping(server: APIServer, modelContext: ModelContext) async {}

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        defaults.removePersistentDomain(forName: "EchoStoryTests")
        let compactor = ChatCompactor { messages, config in
            try await Task.sleep(for: .milliseconds(arguments.contains("--slow-compact") ? 8_000 : 150))
            guard messages.count == 2, messages.allSatisfy({ $0.references.isEmpty && $0.uploads.isEmpty }),
                  !arguments.contains("--compact-error") else { throw ChatCompactionError.invalidSummary }
            if arguments.contains("--compact-ui"), let input = messages.last?.content,
               input.contains("Recheck warning") {
                guard input.contains("If the lighthouse flashes twice"), !input.contains("Mira saw a light") else {
                    throw ChatCompactionError.invalidSummary
                }
                return "Rebuilt from the first warning (#2). [\(config.selectedModel)]"
            }
            return "<think>Hidden draft</think>Mira saw a light across the water (#1). The star marked the way home (#4). They counted ships by the cliffs. [\(config.selectedModel)]"
        }
        let replies = ChatReplySessions { payload, config, _, container in
            let (stream, continuation) = AsyncStream<ChatReplyStreamEvent>.makeStream()
            let task = Task {
                defer { continuation.finish() }
                do {
                    let request = try await ChatMediaReader(modelContainer: container)
                        .prepare(payload, support: config.attachmentSupport, scope: config.attachmentScope)
                    if arguments.contains("--compact-ui") {
                        let summary = request.first { $0.content.contains("Mira saw a light") ||
                            $0.content.contains("Rebuilt from the first warning") }
                        let exact = summary?.content.contains("If the lighthouse flashes twice") == true
                        let reply = summary == nil ? "Full conversation" : (exact ? "Original quote recalled" : "Summary applied")
                        continuation.yield(.chunk(reply + " · " + config.selectedModel))
                        continuation.yield(.finished)
                        return
                    }
                    let hasPhoto = request.last?.uploads.contains { $0.file.kind == .image } == true
                    if !hasPhoto {
                        continuation.yield(.chunk("<think>Checking the timetable and the station map."))
                        try await Task.sleep(for: .seconds(arguments.contains("--slow-reply") ? 60 : 13))
                    }
                    try Task.checkCancellation()
                    continuation.yield(.chunk(hasPhoto ? "The photo came through." : "</think>The night train leaves at eleven."))
                    continuation.yield(.finished)
                } catch {
                    if !Task.isCancelled {
                        continuation.yield(.failed(ChatReplyFailure(kind: .unknown, message: "Media unavailable.")))
                    }
                }
            }
            return ChatReplyEventStream(stream: stream, cancel: { task.cancel() })
        }
        super.init(defaults: defaults, replySessions: replies, compactor: compactor, fetchProperties: { _, model in
            ModelCapabilities(levels: ["low", "medium", "high"], contextLength: arguments.contains("--small-context") ? 2_048 : 128_000,
                              inputModalities: model == "Text only" ? ["text"] : ["text", "image", "file"])
        }, fetchModels: { _ in
            [OpenRouterModel(id: "Studio Vision"), OpenRouterModel(id: "Text only")]
        })
        let context = container.mainContext
        let server = APIServer(name: "Studio", baseURL: "https://studio.invalid",
                               selectedModel: arguments.contains("--text-only") ? "Text only" : "Studio Vision",
                               availableModels: ["Studio Vision", "Text only"], type: .openai, connectionStatus: .online)
        context.insert(server)
        selectedServer = server
        if arguments.contains("--servers") {
            server.baseURL = "https://192.0.2.12:13576"
            let router = APIServer(name: "OpenRouter", baseURL: "https://openrouter.ai",
                                   selectedModel: "deepseek/deepseek-v4-pro", type: .openrouter, connectionStatus: .online)
            context.insert(router)
            selectedServer = router
            context.insert(APIServer(name: "Gateway", baseURL: "https://gateway.example.com/v1",
                                     selectedModel: "Orchid", type: .openai, connectionStatus: .offline))
        }
        if arguments.contains("--server-preview") {
            server.baseURL = "https://192.0.2.12:13576"
            if arguments.contains("--long-model") {
                server.selectedModel = "Studio-Vision-1.5-30B-Instruction-Tuned-2026"
                server.availableModels.append(server.selectedModel)
            }
            server.customCACertificateData = Data([1, 2, 3])
            server.customCACertificateName = "studio-root-ca.crt"
            server.allowInsecureTLS = true
        }
        if !arguments.contains("--empty-home") {
            let mira = character("Mira", symbol: "moon.stars.fill", color: .systemIndigo)
            let yuki = character("Yuki", symbol: "tram.fill", color: .systemTeal)
            let mentor = character("Swift Mentor", symbol: "swift", color: .systemOrange)
            mentor.greeting = "What are we building today?"
            let folder = ChatFolder(name: "Stories", symbolName: "book.closed")
            let work = ChatFolder(name: "Work", symbolName: "briefcase", sortIndex: 1)
            for bot in [mira, yuki, mentor] {
                context.insert(bot)
                (bot === mentor ? work : folder).setContains(true, botID: bot.id)
            }
            context.insert(folder)
            context.insert(work)
            let scenario = StoryScenario(title: "Night train", greeting: "The station clock has stopped.",
                                         prompt: "Start at an abandoned station.", cover: yuki.avatarData)
            mira.scenariosData = try! StoryScenario.encode([scenario, StoryScenario(title: "The island")])
            yuki.scenariosData = try! StoryScenario.encode([scenario])
            let now = Date()
            let palette = MomentDesign.Palette.allCases.first { arguments.contains("--" + $0.rawValue) } ?? .harbor
            let quote = ChatMessageEntity(text: "If the lighthouse flashes twice, don’t answer.", isUser: false,
                                          index: 1, timestamp: now.addingTimeInterval(-3600))
            quote.bookmarkedAt = now
            quote.momentDesignData = try! PropertyListEncoder().encode(MomentDesign(palette: palette))
            let photo = ChatMessageEntity(text: "What do these symbols mean?", isUser: true, index: 2,
                                          timestamp: now.addingTimeInterval(-2000))
            var uploads = [try! ChatUpload.photo(mira.avatarData!), try! ChatUpload.photo(yuki.avatarData!)]
            if arguments.contains("--mixed-photos") {
                uploads.insert(try! ChatUpload(name: "Map.txt", kind: .text, data: Data("Walk north.".utf8)), at: 1)
                uploads.append(try! ChatUpload.photo(mentor.avatarData!))
            }
            try! photo.attach(uploads)
            let history = ChatHistory(messages: [
                ChatMessageEntity(text: "I see a light across the water.", isUser: true, index: 0),
                quote, photo, ChatMessageEntity(text: "A star marks the way home.", isUser: false, index: 3, timestamp: now)
            ], bot: mira)
            let middle = arguments.contains("--middle-story")
            if arguments.contains("--long-story") || middle {
                if middle { quote.bookmarkedAt = nil }
                for index in 4..<124 {
                    let message = ChatMessageEntity(
                        text: "Later, near the cliffs, we counted the ships. Entry \(index)",
                        isUser: index.isMultiple(of: 2), index: index, timestamp: now
                    )
                    if middle && index == 63 { message.bookmarkedAt = now }
                    history.messages.append(message)
                }
            }
            history.storyTitle = "The lighthouse"
            context.insert(history)
            let old = ChatHistory(messages: [
                ChatMessageEntity(text: "The lost compass points west.", isUser: false, index: 0)
            ], date: now.addingTimeInterval(-7600), bot: mira)
            old.storyTitle = "At the harbor"
            old.storyCover = yuki.avatarData
            if arguments.contains("--several-moments"), let message = old.messages.first {
                message.bookmarkedAt = now.addingTimeInterval(-1300)
                message.momentDesignData = try! PropertyListEncoder().encode(
                    MomentDesign(palette: .lagoon, typeface: .rounded, useStoryCover: false)
                )
            }
            context.insert(old)
            if !arguments.contains("--single-scenario") {
                let t = now.addingTimeInterval(-4800)
                let message = ChatMessageEntity(text: "One more hour until Kyoto.", isUser: false, index: 0, timestamp: t)
                var messages = [message]
                if arguments.contains("--shared-documents") {
                    let docs = ChatMessageEntity(text: "", isUser: true, index: 1, timestamp: t)
                    let pdf = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 300, height: 190)).pdfData { page in
                        page.beginPage()
                        ("Night train • Platform 9" as NSString).draw(at: CGPoint(x: 22, y: 36),
                            withAttributes: [.font: UIFont.systemFont(ofSize: 20, weight: .semibold)])
                    }
                    try! docs.attach([
                        ChatUpload(name: "Travel notes.txt", kind: .text, data: Data("Meet at platform nine.".utf8)),
                        ChatUpload(name: "Ticket.pdf", kind: .pdf, data: pdf)
                    ])
                    messages.append(docs)
                }
                context.insert(ChatHistory(messages: messages, date: t, bot: yuki))
            }
        }
        try! context.save()
    }

    private func character(_ name: String, symbol: String, color: UIColor) -> BotModel {
        let avatar = UIGraphicsImageRenderer(size: CGSize(width: 220, height: 220)).image { _ in
            color.setFill()
            UIRectFill(CGRect(x: 0, y: 0, width: 220, height: 220))
            let configuration = UIImage.SymbolConfiguration(pointSize: 102, weight: .medium)
            let mark = UIImage(systemName: symbol, withConfiguration: configuration)?.withTintColor(.white)
            if let mark { mark.draw(at: CGPoint(x: 110 - mark.size.width / 2, y: 110 - mark.size.height / 2)) }
        }
        return BotModel(name: name, subtitle: "Storyteller", date: "", avatarSystemName: symbol,
                        iconColorName: "blue", isPinned: false, avatarData: avatar.jpegData(compressionQuality: 0.9),
                        greeting: "")
    }
}

struct StoriesUITestHost: View {
    @StateObject private var fixture = StoryFixture()

    var body: some View {
        Group {
            if ProcessInfo.processInfo.arguments.contains("--servers") {
                APIManagerView(selectedServer: $fixture.selectedServer)
            } else if ProcessInfo.processInfo.arguments.contains("--server-preview") {
                CreateAPIServerView(editingServer: fixture.selectedServer)
            } else {
                MainPage()
            }
        }
        .modelContainer(fixture.container)
        .defaultAppStorage(fixture.defaults)
        .environmentObject(fixture as APIManager)
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("--light-preview") ? .light : .dark)
        .onAppear {
            // Headless simulators may rotate the device without rotating the window.
            if ProcessInfo.processInfo.arguments.contains("--landscape-chat"),
               let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight))
            }
        }
    }
}
#endif
