import Foundation
import ImageIO
import SwiftData
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import FrontendAI

@MainActor
struct ChatAttachmentTests {
    private let full = AttachmentSupport(photos: true, pdf: true)
    private let imageOnly = AttachmentSupport(photos: true, pdf: false)

    private func fixtures() throws -> [ChatUpload] {
        let png = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 24)).pngData { drawing in
            UIColor.blue.setFill()
            drawing.fill(CGRect(x: 0, y: 0, width: 40, height: 24))
        }
        let pdf = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 40, height: 24)).pdfData { drawing in
            drawing.beginPage()
            drawing.fill(CGRect(x: 0, y: 0, width: 40, height: 24))
        }
        return try [
            .photo(png), ChatUpload(name: "Map.pdf", kind: .pdf, data: pdf),
            ChatUpload(name: "Notes.md", kind: .text, data: Data("A night train".utf8))
        ]
    }

    private func character(_ context: ModelContext) -> BotModel {
        let bot = BotModel(name: "Mira", subtitle: "", date: "", avatarSystemName: "moon",
                           iconColorName: "blue", isPinned: false, greeting: "")
        context.insert(bot)
        return bot
    }

    @Test func filePickerRequiresSupportedTypesAndClosesWhenTheyChange() {
        let draft = ChatAttachmentDraft()
        #expect(draft.support.fileTypes.isEmpty)
        draft.showsMenu = true
        draft.choose(.files)
        draft.menuDidDisappear()
        #expect(!draft.showsFiles)

        draft.configure(for: nil, support: imageOnly)
        #expect(draft.support.fileTypes.contains(.image))
        #expect(!draft.support.fileTypes.contains(.pdf))
        draft.showsMenu = true
        draft.choose(.files)
        draft.menuDidDisappear()
        #expect(draft.showsFiles)
        draft.configure(for: nil, support: imageOnly)
        #expect(draft.showsFiles)
        draft.configure(for: nil, support: .none)
        #expect(!draft.showsFiles)
        #expect(draft.support.fileTypes.isEmpty)
        draft.configure(for: nil, support: .init(photos: false, pdf: true))
        #expect(draft.support.fileTypes.contains(.pdf))
        #expect(!draft.support.fileTypes.contains(.image))
        #expect(!draft.showsFiles)
    }

    @Test func validatesFilesAndOnlyEnablesAdvertisedInputs() throws {
        let files = try fixtures()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for item in files {
            let url = folder.appendingPathComponent(item.file.name)
            try item.data.write(to: url)
            #expect(try ChatUpload.read(url: url, support: full).file.kind == item.file.kind)
            #expect(throws: AttachmentError.unsupported) { try ChatUpload.read(url: url, support: .none) }
        }
        #expect(throws: AttachmentError.unsupported) { try ChatUpload.validate(files, for: imageOnly) }
        #expect(throws: AttachmentError.totalSize) { try ChatUpload.validate(files + files, for: full) }
        #expect(throws: AttachmentError.invalid) { try ChatUpload(name: "broken.txt", kind: .text, data: Data([0, 0xff])) }
        #expect(throws: AttachmentError.invalid) { try ChatUpload(name: "broken.pdf", kind: .pdf, data: Data("%PDF-fake".utf8)) }
        #expect(throws: AttachmentError.textSize) {
            try ChatUpload(name: "big.csv", kind: .text, data: Data(repeating: 65, count: ChatUpload.maximumTextBytes + 1))
        }
        #expect(throws: AttachmentError.unavailable) { try ChatUpload(file: files[0].file, storedBytes: Data()) }
        let photo = try #require(CGImageSourceCreateWithData(files[0].data as CFData, nil))
        let properties = CGImageSourceCopyPropertiesAtIndex(photo, 0, nil) as? [String: Any]
        #expect(properties?[kCGImagePropertyGPSDictionary as String] == nil)
    }

    @Test func supportFollowsTheEndpointAndTheSelectedModel() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = ModelCapabilitiesStore(defaults: defaults, fetchProperties: { _, _ in throw URLError(.timedOut) })
        let request = APIModelCatalogRequest(type: .openai, baseURL: "https://studio.invalid", apiKey: "", tlsPolicy: .strict)
        let key = ModelCapabilitiesStore.Key(type: .openai, baseURL: request.baseURL, modelID: "gpt-4o")
        let official = ModelCapabilitiesStore.Key(type: .openai, baseURL: "https://api.openai.com", modelID: "gpt-4o-2024-08-06")
        #expect(store.forGeneration(official).attachments == full)
        #expect(store.forGeneration(key).attachments == .none)
        #expect(ModelCapabilities.officialOpenAI(model: "unknown").attachments == .none)
        let entry = OpenRouterModel(id: "gpt-4o", architecture: .init(modality: "text+image->text"))
        APIModelCatalogCache.storeOpenAIModels([entry.id], for: .openai, baseURL: request.baseURL,
                                                metadata: [entry], defaults: defaults)
        let result = await store.load(key) { request }
        #expect(result?.attachments == imageOnly)
        #expect(store.forGeneration(key).attachments == imageOnly)
        let llama = try JSONDecoder().decode(LlamaModelProperties.self, from: Data(#"{"modalities":{"vision":true}}"#.utf8))
        #expect(llama.capabilities.attachments == imageOnly)
        let router = OpenRouterModel(id: "docs", architecture: .init(inputModalities: ["text", "file"]))
        #expect(router.capabilities(official: true).attachments == .init(photos: false, pdf: true))
        let catalog = Data("""
        {"data":[
          {"id":"local","input_modalities":["text"," Image "]},
          {"id":"restricted","input_modalities":["image"],"architecture":{"input_modalities":["text"]}},
          {"id":"generated","output_modalities":["image"]}
        ]}
        """.utf8)
        let rows = try JSONDecoder().decode(OpenRouterModelList.self, from: catalog).data
        #expect(rows.map { $0.capabilities(official: false).attachments } == [imageOnly, .none, .none])
        let draft = ChatAttachmentDraft()
        draft.configure(for: .init(model: key, scope: Data([1])), support: imageOnly)
        draft.items = [try fixtures()[0]]
        draft.configure(for: .init(model: key, scope: Data([2])), support: full)
        #expect(draft.items.isEmpty)
        #expect(draft.error != nil)
    }

    @Test(arguments: [APIType.openai, .openrouter])
    func sendsImagePDFAndTextThroughTheChatCompletionsTransport(type: APIType) async throws {
        let uploads = try fixtures()
        let messages: [ChatPayloadMessage] = [
            .init(role: "system", content: "Reply briefly"),
            .init(role: "user", content: "What do these mean?", uploads: uploads)
        ]
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AttachmentFixtureProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        var config = ServerConfig(type: type, baseURL: "https://fixture.invalid", selectedModel: "vision", apiKey: nil,
                                  allowInsecureTLS: false, customCACertificateData: nil, thinkingEffort: .automatic,
                                  attachmentSupport: full)
        let result = try await APIService.sendMessage(messages: messages, config: config, session: session)
        #expect(result == "Received")
        config.attachmentSupport = .none
        await #expect(throws: AttachmentError.unsupported) {
            try await APIService.sendMessage(messages: messages, config: config, session: session)
        }
    }

    @Test func attachmentOnlyMessageSurvivesHistoryBranchAndParentDeletion() async throws {
        let container = StoreSchema.previewContainer()
        let context = container.mainContext
        let bot = character(context)
        let uploads = try fixtures()
        let user = ChatMessageModel(content: "", isUser: true, attachments: uploads.map(\.file))
        let history = try #require(try ChatHistoryWriter.save(messages: [user], history: nil, bot: bot, personaID: nil,
                    hasPersonaOverride: false, context: context, uploads: uploads))
        #expect(ChatListOrdering(bots: [bot], histories: [history]).preview(for: bot).subtitle == "You: 3 attachments")
        let reader = ChatHistoryReader(modelContainer: container)
        let restored = try await reader.load(botID: bot.id, preferredID: history.persistentModelID,
                                             rememberedIdentifier: nil, greeting: "")
        let snapshot = try #require(restored)
        #expect(snapshot.messages.first?.attachments == uploads.map(\.file))
        let payload = ChatConversationContext.payload(messages: snapshot.messages, systemPrompt: "")
        let media = ChatMediaReader(modelContainer: container)
        #expect(payload.first?.references.count == 3)
        #expect(payload.first?.uploads.isEmpty == true)
        let hydrated = try await media.prepare(payload, support: full)
        #expect(hydrated.first?.uploads.map(\.data) == uploads.map(\.data))
        await #expect(throws: AttachmentError.unsupported) { try await media.prepare(payload, support: .none) }
        let textOnly = try await media.prepare(payload + [.init(role: "user", content: "Later")], support: .none)
        #expect(textOnly.first?.content == "[Previous attachment omitted]")
        #expect(textOnly.last?.content == "Later")
        let reply = ChatMessageModel(content: "A train.", isUser: false)
        _ = try ChatHistoryWriter.save(messages: [user, reply], history: history, bot: bot, personaID: nil,
                                        hasPersonaOverride: false, context: context)
        let child = try #require(ChatHistoryPersistence.createBranch(from: history, throughMessageID: reply.id, context: context))
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<ChatMediaBlob>()) == 6)
        try ChatHistoryPersistence.deleteAndSave(history, context: context)
        let copy = try #require(child.messages.first { $0.isUser })
        #expect(copy.id != user.id)
        #expect(try context.fetchCount(FetchDescriptor<ChatMediaBlob>()) == 3)
        let reference = ChatMediaReference(messageID: copy.id, file: uploads[0].file)
        #expect(try await media.read(reference).data == uploads[0].data)
        try ChatHistoryPersistence.deleteAndSave(child, context: context)
        #expect(try context.fetchCount(FetchDescriptor<ChatMediaBlob>()) == 0)
    }

    @Test func changingEndpointsDoesNotResendPreviousFiles() async throws {
        let server = APIServer(name: "Local", baseURL: "https://studio.invalid", selectedModel: "vision", type: .openai)
        let container = StoreSchema.previewContainer()
        let context = container.mainContext
        let bot = character(context)
        let entry = ChatMessageEntity(text: "", isUser: true, index: 0)
        let upload = try fixtures()[0].bound(to: server.attachmentScope)
        try entry.attach([upload])
        context.insert(ChatHistory(messages: [entry], bot: bot))
        try context.save()
        let reader = ChatMediaReader(modelContainer: container)
        let ref = ChatMediaReference(messageID: entry.id, file: upload.file)
        let payload = [ChatPayloadMessage(role: "user", content: "", references: [ref])]
        let prepared = try await reader.prepare(payload, support: full, scope: server.attachmentScope)
        #expect(prepared[0].uploads.count == 1)
        server.baseURL = "https://other.invalid"
        let newScope = server.attachmentScope
        await #expect(throws: AttachmentError.differentServer) {
            try await reader.prepare(payload, support: full, scope: newScope)
        }
        let history = try await reader.prepare(payload + [.init(role: "user", content: "Question")],
                                                support: full, scope: newScope)
        #expect(history[0].uploads.isEmpty)
        #expect(history[0].references.isEmpty)
    }

    @Test func failureDoesNotLeavePartialMediaOrLoseExistingPhotos() throws {
        let container = StoreSchema.previewContainer()
        let context = container.mainContext
        let bot = character(context)
        let uploads = try fixtures()
        let original = ChatMessageModel(content: "", isUser: true, attachments: [uploads[0].file])
        let history = try #require(try ChatHistoryWriter.save(messages: [original], history: nil, bot: bot, personaID: nil,
                    hasPersonaOverride: false, context: context, uploads: [uploads[0]]))
        let extra = ChatMessageModel(content: "", isUser: true, attachments: [uploads[1].file])
        #expect(throws: CocoaError.self) {
            try ChatHistoryWriter.save(messages: [original, extra], history: history, bot: bot, personaID: nil,
                                       hasPersonaOverride: false, context: context, uploads: [uploads[1]],
                                       saveContext: { _ in throw CocoaError(.fileWriteOutOfSpace) })
        }
        #expect(try context.fetchCount(FetchDescriptor<ChatMediaBlob>()) == 1)
        #expect(history.messages.count == 1)
        #expect(history.messages.first?.media.first?.bytes == uploads.first?.data)
    }

    @Test func standaloneDatabaseBackupKeepsMediaStoriesAndBookmarks() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let active = folder.appendingPathComponent("active.store")
        let copy = folder.appendingPathComponent("copy.store")
        func store(_ url: URL) throws -> ModelContainer {
            let schema = StoreSchema.make()
            return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
        }
        let container = try store(active)
        let bot = character(container.mainContext)
        let uploads = try fixtures()
        let entry = ChatMessageEntity(text: "Photo", isUser: true, index: 0)
        try entry.attach(uploads)
        entry.bookmarkedAt = .now
        let history = ChatHistory(messages: [entry], bot: bot)
        history.storyTitle = "The Harbor"
        history.storyCover = uploads[0].data
        container.mainContext.insert(history)
        try container.mainContext.save()
        try PortableStoreSnapshot.write(from: active, to: copy)
        let backup = try store(copy)
        let restored = try #require(try backup.mainContext.fetch(FetchDescriptor<ChatHistory>()).first)
        #expect(restored.storyTitle == history.storyTitle)
        #expect(restored.storyCover == history.storyCover)
        let message = try #require(restored.messages.first)
        #expect(message.bookmarkedAt != nil)
        #expect(message.attachments == uploads.map(\.file))
        #expect(Set(message.media.map(\.bytes)) == Set(uploads.map(\.data)))
    }
}

/// Verify the actual URLSession request body and return an SSE response locally.
private final class AttachmentFixtureProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var bytes = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 8192)
            while true {
                let read = stream.read(&buffer, maxLength: buffer.count)
                if read <= 0 { break }
                bytes.append(contentsOf: buffer.prefix(read))
            }
        }
        guard let url = request.url, url.host == "fixture.invalid", url.path.hasSuffix("/chat/completions"),
              let body = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let messages = body["messages"] as? [[String: Any]],
              messages.first?["content"] as? String == "Reply briefly",
              let parts = messages.last?["content"] as? [[String: Any]],
              parts.compactMap({ $0["type"] as? String }) == ["text", "image_url", "file", "text"],
              let image = parts[1]["image_url"] as? [String: String], image["url"]?.hasPrefix("data:image/jpeg;base64,") == true,
              let file = parts[2]["file"] as? [String: String], file["filename"] == "Map.pdf",
              file["file_data"]?.hasPrefix("data:application/pdf;base64,") == true,
              (parts[3]["text"] as? String)?.contains("A night train") == true,
              let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                              headerFields: ["Content-Type": "text/event-stream"]) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let event = #"data: {"choices":[{"index":0,"delta":{"content":"Received"},"finish_reason":"stop"}]}"#
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data((event + "\n\ndata: [DONE]\n\n").utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
