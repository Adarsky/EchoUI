import Foundation
import SwiftData

extension ChatView {
        // MARK: - History (load/save)
        @MainActor
        func loadHistory(preferredID: PersistentIdentifier? = nil) {
            guard canAccessCurrentChat, !isGenerating else { return }
            historyLoadTask?.cancel()
            replySession = nil
            if let session = apiManager.replySessions.session(for: botID, historyID: preferredID) {
                cancelHistoryLoading()
                historyLoadFailed = false
                hasLoadedInitialHistory = true
                if currentHistory?.persistentModelID != session.historyID { attachmentDraft.clear() }
                replySession = session
                currentHistory = session.history
                applyPersonaOverride(from: session.history)
                ChatHistoryReader.remember(session.history)
                messages = session.messages
                jump = ChatJump.target(pendingDestination, in: messages)
                pendingDestination = nil
                return
            }
            let requestID = UUID()
            historyLoadID = requestID
            isLoadingHistory = true
            historyLoadFailed = false
            let container = modelContext.container
            let identifier = UserDefaults.standard.string(forKey: ChatHistoryReader.selectionKey(for: botID))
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
                await finishHistoryLoad(result, requestID: requestID)
            }
        }

        @MainActor
        private func finishHistoryLoad(_ result: sending Result<ChatHistorySnapshot?, Error>, requestID: UUID) {
            guard historyLoadID == requestID else { return }
            defer {
                isLoadingHistory = false
                historyLoadTask = nil
                historyLoadID = nil
            }
            guard !Task.isCancelled, canAccessCurrentChat else { return }
            do {
                if let snapshot = try result.get() {
                    let history = try snapshot.history(for: botID, in: modelContext)
                    if currentHistory?.persistentModelID != history.persistentModelID { attachmentDraft.clear() }
                    currentHistory = history
                    applyPersonaOverride(from: history)
                    ChatHistoryReader.remember(history)
                    apiManager.replySessions.restoreThinking(in: snapshot, for: botID)
                    messages = snapshot.messages
                    jump = pendingDestination?.historyID == snapshot.id ? ChatJump.target(pendingDestination, in: messages) : nil
                    pendingDestination = nil
                } else {
                    resetConversation()
                }
                hasLoadedInitialHistory = true
                offerFirstStoryIfNeeded()
            } catch {
                hasLoadedInitialHistory = false
                // The full-screen retry view already explains the failure.
                historyLoadFailed = true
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

        func resetDeletedHistory() {
            cancelHistoryLoading()
            if isGenerating { cancelGeneration() }
            UserDefaults.standard.removeObject(forKey: ChatHistoryReader.selectionKey(for: botID))
            historyLoadFailed = false
            // Return to the latest remaining conversation unless the user selects one first.
            hasLoadedInitialHistory = false
            selectedMessageIDs = nil
            resetConversation(messages: [])
        }

        func resetConversation(messages: [ChatMessageModel]? = nil, persona: PersonaModel? = nil, hasPersonaOverride: Bool = false) {
            currentHistory = nil
            replySession = nil
            attachmentDraft.clear()
            jump = nil
            pendingDestination = nil
            chatPersonaID = persona?.id
            hasChatPersonaOverride = hasPersonaOverride
            self.messages = messages ?? initialMessages
        }

        @MainActor
        @discardableResult
        func saveChatHistory() -> Bool {
            saveChatHistory(messages: messages, createEmptyHistory: false)
        }

        @MainActor
        func saveOutgoingMessage(uploads: [ChatUpload]) -> Bool {
            saveChatHistory(messages: messages, createEmptyHistory: false, uploads: uploads)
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
        private func saveChatHistory(messages: [ChatMessageModel], createEmptyHistory: Bool,
                                     uploads: [ChatUpload] = []) -> Bool {
            if isPreviewSeeded { return true }
            guard !isLoadingHistory, !historyLoadFailed else { return false }
            let firstBeforeSave = currentHistory?.historyID == nil ? self.messages.first?.id : nil
            do {
                currentHistory = try ChatHistoryWriter.save(
                    messages: messages,
                    history: currentHistory,
                    bot: currentBotModel,
                    personaID: chatPersonaID,
                    hasPersonaOverride: hasChatPersonaOverride,
                    context: modelContext,
                    createEmptyHistory: createEmptyHistory,
                    uploads: uploads
                )
                if let currentHistory {
                    if let firstBeforeSave {
                        ChatAppearanceStore.migrateChatID(botID: botID, historyID: currentHistory.historyID,
                                                          firstMessageID: firstBeforeSave)
                    }
                    ChatHistoryReader.remember(currentHistory)
                }
                return true
            } catch {
                toasts.show(.error(
                    "Couldn’t save chat",
                    message: "Your current messages remain open so you can try again."
                ))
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
                toasts.show(.error(
                    "Couldn’t branch chat",
                    message: "Please wait for the message to finish and try again."
                ))
                return
            }

            do {
                try modelContext.save()
            } catch {
                modelContext.rollback()
                toasts.show(.error(
                    "Couldn’t save branch",
                    message: "The original chat is unchanged. Please try again."
                ))
                return
            }

            loadSelectedHistory(branch)
            toasts.show(.branched)
        }

        @MainActor
        func openParentChat() {
            guard !isGenerating, !isLoadingHistory, canAccessCurrentChat, let parentHistoryID = currentHistory?.parentHistoryID else { return }
            do {
                let descriptor = FetchDescriptor<ChatHistory>(
                    predicate: #Predicate { $0.historyID == parentHistoryID && $0.botID == botID }
                )
                guard let parent = try modelContext.fetch(descriptor).first else {
                    toasts.show(.error("Original chat unavailable", message: "It may have been deleted."))
                    return
                }
                guard saveChatHistory() else { return }
                loadSelectedHistory(parent)
                toasts.clear()
            } catch {
                toasts.show(.error("Couldn’t open original chat", message: "Please try again."))
            }
        }

        @MainActor
        func loadSelectedHistory(_ history: ChatHistory) {
            guard !isGenerating, history.botID == botID, canAccessCurrentChat else { return }
            loadHistory(preferredID: history.persistentModelID)
        }

        @MainActor
        private func applyPersonaOverride(from history: ChatHistory) {
            chatPersonaID = history.personaID
            hasChatPersonaOverride = history.hasPersonaOverride
        }
}
