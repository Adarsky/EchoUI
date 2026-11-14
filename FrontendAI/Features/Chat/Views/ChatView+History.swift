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
            savedBotModel = allBots.first { $0.id == botID }
            let container = modelContext.container
            let identifier = UserDefaults.standard.string(forKey: lastOpenedHistoryDefaultsKey)
            let requestedBotID = botID
            historyLoadTask = Task { @MainActor in
                defer {
                    if historyLoadID == requestID {
                        isLoadingHistory = false
                        historyLoadTask = nil
                        historyLoadID = nil
                    }
                }
                do {
                    let read = Task.detached(priority: .userInitiated) {
                        let reader = ChatHistoryReader(modelContainer: container)
                        return try await reader.load(botID: requestedBotID, preferredID: preferredID,
                                                     rememberedIdentifier: identifier)
                    }
                    let snapshot = try await withTaskCancellationHandler {
                        try await read.value
                    } onCancel: {
                        read.cancel()
                    }
                    try Task.checkCancellation()
                    guard historyLoadID == requestID, canAccessCurrentChat else { return }
                    var restored: [ChatMessageModel] = []
                    if let snapshot {
                        restored.reserveCapacity(snapshot.messages.count)
                        for (index, value) in snapshot.messages.enumerated() {
                            if index.isMultiple(of: 24) {
                                await Task.yield()
                                try Task.checkCancellation()
                                guard historyLoadID == requestID, canAccessCurrentChat else { return }
                            }
                            let message = value.makeMessage(greeting: currentGreeting, index: index)
                            if !message.isDiscardableEmptyAssistantPlaceholder { restored.append(message) }
                        }
                        let savedID = snapshot.id
                        var descriptor = FetchDescriptor<ChatHistory>(predicate: #Predicate { $0.persistentModelID == savedID })
                        descriptor.fetchLimit = 1
                        guard let history = try modelContext.fetch(descriptor).first else {
                            throw CocoaError(.validationMissingMandatoryProperty)
                        }
                        currentHistory = history
                        applyPersonaOverride(from: history)
                        rememberOpenedHistory(history)
                    } else {
                        currentHistory = nil
                        chatPersonaID = nil
                        hasChatPersonaOverride = false
                        restored = [ChatMessageModel(content: currentGreeting, isUser: false, isGreeting: true)]
                    }
                    resetInitialMessagePositioning()
                    messages = restored
                    hasLoadedInitialHistory = true
                    isManualHistoryLoad = manual
                    refreshActiveAppearance()
                } catch is CancellationError {
                    // Navigation or a newer selection superseded this read.
                } catch {
                    guard historyLoadID == requestID else { return }
                    hasLoadedInitialHistory = false
                    historyLoadFailed = true
                    notification = .error("Couldn’t load chat", message: "Please reopen this chat to try again.")
                }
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
            if isPreviewSeeded { return true }
            guard !isLoadingHistory, !historyLoadFailed else { return false }
            savedBotModel = currentBotModel
            do {
                currentHistory = try ChatHistoryWriter.save(
                    messages: messages,
                    history: currentHistory,
                    bot: savedBotModel,
                    personaID: chatPersonaID,
                    hasPersonaOverride: hasChatPersonaOverride,
                    context: modelContext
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

            if savedBotModel == nil {
                savedBotModel = allBots.first(where: { $0.id == botID })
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
