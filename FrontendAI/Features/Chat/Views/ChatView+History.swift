import Foundation
import SwiftData

extension ChatView {
        private var lastOpenedHistoryDefaultsKey: String {
            "lastOpenedChatHistory.\(botID.uuidString.lowercased())"
        }

        // MARK: - History (load/save)
        func loadHistory() {
            beginHistoryLoad(preferredID: nil, manual: false)
        }

        @MainActor
        private func beginHistoryLoad(preferredID: PersistentIdentifier?, manual: Bool) {
            guard canAccessCurrentChat, !isGenerating else { return }
            historyLoadTask?.cancel()
            let requestID = UUID()
            historyLoadID = requestID
            isLoadingHistory = true
            historyLoadFailed = false
            let container = modelContext.container
            let identifier = UserDefaults.standard.string(forKey: lastOpenedHistoryDefaultsKey)
            let requestedBotID = botID
            let greeting = bot.greeting
            // Start the read while the main actor lays out the destination.
            historyLoadTask = Task.detached(priority: .userInitiated) {
                let reader = ChatHistoryReader(modelContainer: container)
                let result: Result<ChatHistorySnapshot?, Error>
                do {
                    result = .success(try await reader.load(botID: requestedBotID, preferredID: preferredID,
                                                            rememberedIdentifier: identifier, greeting: greeting))
                } catch {
                    result = .failure(error)
                }
                await finishHistoryLoad(result, requestID: requestID, manual: manual)
            }
        }

        @MainActor
        private func finishHistoryLoad(_ result: sending Result<ChatHistorySnapshot?, Error>, requestID: UUID, manual: Bool) {
            guard historyLoadID == requestID else { return }
            defer {
                isLoadingHistory = false
                historyLoadTask = nil
                historyLoadID = nil
            }
            guard !Task.isCancelled, canAccessCurrentChat else { return }
            do {
                if let snapshot = try result.get() {
                    let savedID = snapshot.id
                    var descriptor = FetchDescriptor<ChatHistory>(predicate: #Predicate { $0.persistentModelID == savedID })
                    descriptor.fetchLimit = 1
                    guard let history = try modelContext.fetch(descriptor).first else {
                        throw CocoaError(.validationMissingMandatoryProperty)
                    }
                    currentHistory = history
                    applyPersonaOverride(from: history)
                    rememberOpenedHistory(history)
                    messages = snapshot.messages
                } else {
                    currentHistory = nil
                    chatPersonaID = nil
                    hasChatPersonaOverride = false
                    messages = initialMessages
                }
                resetInitialMessagePositioning()
                hasLoadedInitialHistory = true
                isManualHistoryLoad = manual
            } catch {
                hasLoadedInitialHistory = false
                historyLoadFailed = true
                notification = .error("Couldn’t load chat", message: "Please reopen this chat to try again.")
            }
        }

        @MainActor
        func cancelHistoryLoading() {
            if isLoadingHistory { hasLoadedInitialHistory = false }
            historyLoadTask?.cancel()
            historyLoadTask = nil
            historyLoadID = nil
            isLoadingHistory = false
        }

        @MainActor
        @discardableResult
        func saveChatHistory() -> Bool {
            saveChatHistory(messages: messages, createEmptyHistory: false)
        }

        @MainActor
        @discardableResult
        func deleteMessages(ids: Set<UUID>) -> Bool {
            guard !ids.isEmpty, !isGenerating, !isLoadingHistory, !historyLoadFailed,
                  canAccessCurrentChat else { return false }
            let remaining = messages.filter { !ids.contains($0.id) }
            guard remaining.count < messages.count,
                  saveChatHistory(messages: remaining, createEmptyHistory: true) else { return false }
            messages = remaining
            return true
        }

        @MainActor
        private func saveChatHistory(messages: [ChatMessageModel], createEmptyHistory: Bool) -> Bool {
            if isPreviewSeeded { return true }
            guard !isLoadingHistory, !historyLoadFailed else { return false }
            do {
                currentHistory = try ChatHistoryWriter.save(
                    messages: messages,
                    history: currentHistory,
                    bot: currentBotModel,
                    personaID: chatPersonaID,
                    hasPersonaOverride: hasChatPersonaOverride,
                    context: modelContext,
                    createEmptyHistory: createEmptyHistory
                )
                if let currentHistory {
                    rememberOpenedHistory(currentHistory)
                }
                return true
            } catch {
                notification = .error(
                    "Couldn’t save chat",
                    message: "Your current messages remain open so you can try again."
                )
                return false
            }
        }

        @MainActor
        func branchChat(at messageID: UUID) {
            guard !isGenerating, !isLoadingHistory, canAccessCurrentChat else { return }
            guard let selectedMessage = messages.first(where: { $0.id == messageID }),
                  !selectedMessage.isUser else {
                return
            }

            guard saveChatHistory() else { return }

            guard let parent = currentHistory,
                  let branch = ChatHistoryPersistence.createBranch(
                    from: parent,
                    throughMessageID: messageID,
                    context: modelContext
                  ) else {
                notification = .error(
                    "Couldn’t branch chat",
                    message: "Please wait for the message to finish and try again."
                )
                return
            }

            do {
                try modelContext.save()
            } catch {
                ChatHistoryPersistence.delete(branch, context: modelContext)
                notification = .error(
                    "Couldn’t save branch",
                    message: "The original chat is unchanged. Please try again."
                )
                return
            }

            loadSelectedHistory(branch)
            notification = .branched
        }

        @MainActor
        func openParentChat() {
            guard !isGenerating, !isLoadingHistory, canAccessCurrentChat, let parentHistoryID = currentHistory?.parentHistoryID else { return }
            do {
                let descriptor = FetchDescriptor<ChatHistory>(
                    predicate: #Predicate { $0.historyID == parentHistoryID && $0.botID == botID }
                )
                guard let parent = try modelContext.fetch(descriptor).first else {
                    notification = .error("Original chat unavailable", message: "It may have been deleted.")
                    return
                }
                guard saveChatHistory() else { return }
                loadSelectedHistory(parent)
                notification = nil
            } catch {
                notification = .error("Couldn’t open original chat", message: "Please try again.")
            }
        }

        @MainActor
        func loadSelectedHistory(_ history: ChatHistory) {
            guard !isGenerating, history.botID == botID, canAccessCurrentChat else { return }
            beginHistoryLoad(preferredID: history.persistentModelID, manual: true)
        }

        private func rememberOpenedHistory(_ history: ChatHistory) {
            UserDefaults.standard.set(history.ensureHistoryID().uuidString, forKey: lastOpenedHistoryDefaultsKey)
        }

        @MainActor
        private func applyPersonaOverride(from history: ChatHistory) {
            chatPersonaID = history.personaID
            hasChatPersonaOverride = history.hasPersonaOverride
        }
}
