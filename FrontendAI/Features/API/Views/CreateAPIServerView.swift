import SwiftUI
import SwiftData
import UniformTypeIdentifiers

// MARK: - Create/Edit API Server View

struct CreateAPIServerView: View {
    private enum HTTPAPIKeyWarningAction {
        case save
        case loadModels
    }

    @EnvironmentObject private var apiManager: APIManager
    @Environment(\.dismiss) var dismiss
    @Environment(\.modelContext) var modelContext

    @State private var name: String = ""
    @State private var baseURL: String = ""
    @State private var selectedModel: String = ""
    @State private var availableModels: [String] = []
    @State private var openRouterModels: [OpenRouterModel] = []
    @State private var loadedOpenRouterModelsBaseURL: String? = nil
    @State private var modelLoadMessage: String = ""
    @State private var selectedType: APIType = .openai
    @State private var selectedThinkingEffort: APIThinkingEffort = .defaultValue
    @State private var effortFeedback = ThinkingEffortFeedback()
    @State private var trustedModelRequest: APIModelCatalogRequest?
    @State private var loadedKey: ModelCapabilitiesStore.Key?
    @State private var loadedProperties = ModelCapabilities()
    @State private var apiKey: String = ""
    @State private var previousRequest: APIModelCatalogRequest?
    @State private var modelLoadTask: Task<Void, Never>?
    @State private var saveTask: Task<Void, Never>?
    @State private var hasUnmatchedCredential = false
    @State private var credentialReadFailed = false
    @State private var allowInsecureTLS: Bool = false
    @State private var customCACertificateData: Data? = nil
    @State private var customCACertificateName: String = ""
    @State private var isImportingTLSCertificate: Bool = false
    @State private var showTLSImportError: Bool = false
    @State private var tlsImportErrorMessage: String = ""
    @State private var confirmCertificateRemoval = false
    @State private var showTLSConfigurationAlert: Bool = false
    @State private var showHTTPAPIKeyWarning: Bool = false
    @State private var pendingHTTPAPIKeyWarningAction: HTTPAPIKeyWarningAction? = nil
    @State private var showOpenRouterModelAlert: Bool = false
    @State private var openRouterModelAlertMessage: String = ""
    @State private var showOpenRouterModelSearch: Bool = false
    @State private var openRouterModelSearchText: String = ""
    @State private var showServerSaveError: Bool = false
    @State private var serverSaveErrorMessage: String = ""

    private let maxServerNameLength = APIServer.maximumNameLength

    var editingServer: APIServer? = nil

    private var isLoadingModels: Bool { modelLoadTask != nil }
    private var isSavingServer: Bool { saveTask != nil }

    private var modelRequest: APIModelCatalogRequest {
        APIModelCatalogRequest(
            type: selectedType,
            baseURL: selectedType.normalizedBaseURL(baseURL),
            apiKey: apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
            tlsPolicy: TLSPolicy(
                allowInsecureTLS: effectiveAllowInsecureTLS,
                customCACertificateData: effectiveCustomCACertificateData
            )
        )
    }

    private var isOpenRouter: Bool { selectedType == .openrouter }

    private var usesOfficialOpenRouterCatalog: Bool {
        isOpenRouter && OpenRouterModelCatalogService.requiresOfficialCatalogValidation(baseURL: baseURL)
    }

    private var usesOfficialOpenRouterEndpoint: Bool {
        isOpenRouter && APIType.openrouter.requiresHTTPSForOfficialOpenRouter(baseURL: baseURL)
    }

    private var shouldShowTLSSection: Bool {
        !usesOfficialOpenRouterEndpoint
    }

    private var effectiveAllowInsecureTLS: Bool {
        shouldShowTLSSection && allowInsecureTLS
    }

    private var effectiveCustomCACertificateData: Data? {
        shouldShowTLSSection ? customCACertificateData : nil
    }

    private var effectiveCustomCACertificateName: String {
        shouldShowTLSSection ? customCACertificateName : ""
    }

    var body: some View {
        NavigationStack {
            formContent
        }
    }

    private var formContent: some View {
        Form {
            Section {
                ServerProviderPicker(selection: providerSelection, baseURL: modelRequest.baseURL)
            }
            serverDetailsSection
                .listRowInsets(.vertical, 8)
            modelSelectionSection
                .listRowInsets(.vertical, 8)
            if shouldShowTLSSection {
                tlsSection
                    .listRowInsets(.vertical, 8)
            }
        }
        .environment(\.defaultMinListRowHeight, 64)
        .tint(.blue)
        .listSectionSpacing(.compact)
        .scrollDismissesKeyboard(.interactively)
        .disabled(isSavingServer)
        .interactiveDismissDisabled(isSavingServer)
        .navigationTitle(navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarContent }
        .onAppear {
            guard previousRequest == nil else { return }
            loadExistingServerData()
            previousRequest = modelRequest
            loadCachedModelsForCurrentConfiguration()
            // A draft URL or key needs an explicit model load or selection.
            if editingServer != nil, !credentialReadFailed, !hasUnmatchedCredential {
                trustedModelRequest = modelRequest
                if !isOpenRouter, selectedModel.isEmpty, availableModels.isEmpty, modelRequest.canAutomaticallyRefresh {
                    startModelLoad(selectFirstIfEmpty: false)
                }
            }
        }
        .onDisappear {
            if !showOpenRouterModelSearch { cancelRequests() }
        }
        .onChange(of: modelRequest) { _, request in
            handleRequestChange(request)
        }
        .task(id: discoveryKey) {
            await loadSelectedCapabilities()
        }
        .fileImporter(
            isPresented: $isImportingTLSCertificate,
            allowedContentTypes: [.data],
            allowsMultipleSelection: false,
            onCompletion: handleTLSCertificateImport
        )
        .confirmationDialog("Remove this trusted certificate?", isPresented: $confirmCertificateRemoval,
                            titleVisibility: .visible) {
            Button("Remove Certificate", role: .destructive) {
                customCACertificateData = nil
                customCACertificateName = ""
                allowInsecureTLS = false
            }
        }
        .alert("TLS Certificate Import Failed", isPresented: $showTLSImportError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(tlsImportErrorMessage)
        }
        .alert("TLS Certificate Required", isPresented: $showTLSConfigurationAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Import the exact CA certificate for your endpoint before enabling custom TLS.")
        }
        .alert("API Key Over HTTP", isPresented: $showHTTPAPIKeyWarning) {
            httpAPIKeyWarningButtons
        } message: {
            Text("This endpoint uses plain HTTP. API keys are not sent over HTTP, but chat traffic may still be visible on the network. Continue only for local or fully trusted endpoints.")
        }
        .alert("OpenRouter Model", isPresented: $showOpenRouterModelAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(openRouterModelAlertMessage)
        }
        .alert("Could Not Save API Server", isPresented: $showServerSaveError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(serverSaveErrorMessage)
        }
        .fullScreenCover(isPresented: $showOpenRouterModelSearch) {
            OpenRouterModelSearchView(
                searchText: $openRouterModelSearchText,
                models: openRouterModels,
                isLoadingModels: isLoadingModels,
                isModelLoadDisabled: baseURL.isEmpty || isLoadingModels,
                modelLoadMessage: modelLoadMessage,
                onLoadModels: requestFetchModels,
                onUseTypedModel: useTypedOpenRouterModelID,
                onCancel: {
                    cancelRequests()
                    showOpenRouterModelSearch = false
                },
                onSelectModel: selectOpenRouterModelFromSearch
            )
        }
    }

    private var navigationTitle: String {
        editingServer == nil ? "Add API Server" : "Edit API Server"
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button("Save", role: .confirm) {
                startSave()
            }
            .disabled(!canSave || isSavingServer || (isOpenRouter && isLoadingModels))
        }

        ToolbarItem(placement: .cancellationAction) {
            Button("Cancel") {
                cancelRequests()
                dismiss()
            }
        }
    }

    @ViewBuilder
    private var httpAPIKeyWarningButtons: some View {
        Button("Continue", role: .destructive) {
            continuePendingHTTPAPIKeyAction()
        }
        Button("Cancel", role: .cancel) {
            pendingHTTPAPIKeyWarningAction = nil
        }
    }

    private var providerSelection: Binding<APIType> {
        Binding(get: { selectedType }, set: { type in
            guard type != selectedType else { return }
            // Keep a custom endpoint intact. Switch the default host only on an explicit provider tap.
            let old = modelRequest.baseURL
            if old.isEmpty { apiKey = "" }
            if old.isEmpty || old == "https://api.openai.com" || old == "https://openrouter.ai" {
                baseURL = type == .openrouter ? "https://openrouter.ai" : "https://api.openai.com"
            }
            selectedType = type
        })
    }

    private var serverDetailsSection: some View {
        Section {
            ServerField(title: "Server name", icon: "server.rack") {
                TextField("Name", text: $name)
                    .autocorrectionDisabled()
                    .onChange(of: name) { _, value in name = String(value.prefix(maxServerNameLength)) }
            }
            ServerField(title: "Base URL", icon: "link") {
                TextField(isOpenRouter ? "https://openrouter.ai" : "https://api.openai.com", text: $baseURL)
                    .accessibilityLabel("Base URL")
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .onSubmit { if !isOpenRouter { requestFetchModels() } }
            }
            if isOpenRouter && !usesOfficialOpenRouterEndpoint {
                Button("Use Official OpenRouter URL", systemImage: "arrow.uturn.backward") {
                    baseURL = "https://openrouter.ai"
                }
                .font(.subheadline)
            }
            ServerField(title: "API key", icon: "key") {
                SecureField("Optional", text: $apiKey)
                    .accessibilityLabel("API Key (optional)")
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.oneTimeCode)
                    .privacySensitive()
            }
        } header: {
            Text("Connection")
        } footer: {
            if hasUnmatchedCredential && apiKey.isEmpty {
                Text("The saved key is not linked to this server. Enter a key to replace it.")
                    .foregroundStyle(.orange)
            } else if selectedType.usesInsecureHTTPTransport(baseURL: baseURL) {
                Label("HTTP leaves messages and files unencrypted. API keys are withheld.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
        }
    }

    private var modelSelectionSection: some View {
        Section {
            if isOpenRouter {
                openRouterModelSelectionContent
            } else if availableModels.isEmpty && selectedModel.isEmpty {
                ModelLoadButton(title: "Load Models", isLoading: isLoadingModels, action: requestFetchModels)
                    .disabled(modelRequest.baseURL.isEmpty || isLoadingModels)
            } else {
                openAIModelPickerContent
            }
            thinkingEffortRow
        } header: {
            Text("Model")
        } footer: {
            modelLoadMessageView
        }
    }

    private var selectedModelKey: ModelCapabilitiesStore.Key? {
        guard !selectedModel.isEmpty else { return nil }
        return .init(type: selectedType, baseURL: baseURL, modelID: selectedModel)
    }

    private var discoveryKey: ModelCapabilitiesStore.Key? {
        trustedModelRequest == modelRequest ? selectedModelKey : nil
    }

    private var modelCapabilities: ModelCapabilities? {
        guard !selectedModel.isEmpty else { return nil }
        if isOpenRouter {
            if usesOfficialOpenRouterCatalog && loadedOpenRouterModelsBaseURL == nil { return nil }
            return selectedOpenRouterModel?.capabilities(official: usesOfficialOpenRouterCatalog)
                ?? (usesOfficialOpenRouterCatalog ? nil : ModelCapabilities())
        }
        guard let loadedKey, loadedKey == selectedModelKey else { return nil }
        return loadedProperties
    }

    private var validatedEffort: APIThinkingEffort {
        if let modelCapabilities { return modelCapabilities.resolved(selectedThinkingEffort) }
        return selectedModel == editingServer?.selectedModel ? selectedThinkingEffort : .automatic
    }

    private var effortSelection: Binding<APIThinkingEffort> {
        Binding(
            get: { validatedEffort },
            set: { selectedThinkingEffort = $0 }
        ).withEffortFeedback($effortFeedback)
    }

    private func loadSelectedCapabilities() async {
        guard let key = discoveryKey, let request = trustedModelRequest else { return }
        if isOpenRouter {
            // The search result already carries its own levels. Only upgrade
            // older saved servers that have no detailed catalog yet.
            guard usesOfficialOpenRouterCatalog, editingServer != nil,
                  loadedOpenRouterModelsBaseURL == nil, !isLoadingModels else { return }
            _ = await apiManager.modelCapabilities.load(key) { request }
            guard !Task.isCancelled, discoveryKey == key else { return }
            loadCachedModelsForCurrentConfiguration()
        } else {
            let properties = await apiManager.modelCapabilities.load(key) { request }
            guard !Task.isCancelled, discoveryKey == key else { return }
            loadedProperties = properties ?? ModelCapabilities()
            loadedKey = key
        }
    }

    @ViewBuilder
    private var thinkingEffortRow: some View {
        if !isOpenRouter, let discoveryKey, loadedKey != discoveryKey {
            LabeledContent("Thinking Effort") { ProgressView() }
        } else if let capabilities = modelCapabilities, capabilities.efforts.count > 1 {
            Picker(selection: effortSelection) {
                ForEach(capabilities.efforts) { effort in
                    Text(effort.displayName).tag(effort)
                }
            } label: {
                Label {
                    Text("Thinking Effort")
                } icon: {
                    Image(systemName: "brain").foregroundStyle(.secondary)
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("api.thinking-effort")
            .accessibilityHint("Default lets the model decide how much to reason.")
            .thinkingEffortFeedback(effortFeedback)
        }
    }

    @ViewBuilder
    private var openRouterModelSelectionContent: some View {
        if usesOfficialOpenRouterCatalog {
            Button {
                openOpenRouterModelSearch()
            } label: {
                ServerModelLabel(selection: selectedModel)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("api.model")
        } else {
            TextField("Model ID (e.g. z-ai/glm-5v-turbo)", text: $selectedModel)
                .autocapitalization(.none)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            ModelLoadButton(
                title: openRouterModels.isEmpty ? "Load Models" : "Reload Models",
                isLoading: isLoadingModels,
                action: requestFetchModels
            )
            .disabled(modelRequest.baseURL.isEmpty || isLoadingModels)
            openRouterSearchResultContent
        }
    }

    @ViewBuilder
    private var modelLoadMessageView: some View {
        if !modelLoadMessage.isEmpty {
            Text(modelLoadMessage)
                .font(.footnote)
                .foregroundStyle(!isOpenRouter || openRouterModels.isEmpty ? Color.red : Color.secondary)
        }
    }

    @ViewBuilder
    private var openRouterSearchResultContent: some View {
        let results = openRouterSearchResults
        if !results.isEmpty {
            ForEach(results) { model in
                let select = { selectedModel = model.id }
                Button(action: select) {
                    OpenRouterModelSuggestionRow(model: model, onSelect: select)
                }
                .buttonStyle(.plain)
            }
        } else if hasOpenRouterModelQuery && !openRouterModels.isEmpty {
            Text("No matching OpenRouter models.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } else if hasOpenRouterModelQuery && openRouterModels.isEmpty {
            Text("Load OpenRouter models to search and verify this ID.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var openAIModelPickerContent: some View {
        HStack(spacing: 10) {
            Menu {
                Picker("Select Model", selection: Binding(
                    get: { selectedModel },
                    set: { model in
                        selectedModel = model
                        trustedModelRequest = modelRequest
                    }
                )) {
                    if selectedModel.isEmpty {
                        Text("Choose a model").tag("")
                    } else if !availableModels.contains(selectedModel) {
                        Text(selectedModel).tag(selectedModel)
                    }
                    ForEach(availableModels, id: \.self) { model in
                        Text(model).tag(model)
                    }
                }
            } label: {
                ServerModelLabel(selection: selectedModel)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("api.model")

            Divider().frame(height: 22)
            Button(action: requestFetchModels) {
                Group {
                    if isLoadingModels { ProgressView() }
                    else { Image(systemName: "arrow.clockwise").fontWeight(.medium) }
                }
                .frame(width: 44, height: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Reload Models")
            .disabled(modelRequest.baseURL.isEmpty || isLoadingModels)
        }
    }

    private var tlsSection: some View {
        Section {
            Toggle(isOn: $allowInsecureTLS) {
                Label {
                    Text("Custom CA certificate")
                } icon: {
                    Image(systemName: "lock.shield").foregroundStyle(.secondary)
                }
            }
            .accessibilityIdentifier("api.custom-ca")
            if allowInsecureTLS {
                if customCACertificateData != nil {
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.seal.fill").foregroundStyle(.green).frame(width: 24)
                        Text(customCACertificateName.isEmpty ? "Imported certificate" : customCACertificateName)
                            .font(.subheadline).lineLimit(2).truncationMode(.middle)
                        Spacer(minLength: 0)
                        Menu("Certificate Options", systemImage: "ellipsis.circle") {
                            Button("Replace Certificate", systemImage: "arrow.triangle.2.circlepath") {
                                isImportingTLSCertificate = true
                            }
                            Button("Remove Certificate", systemImage: "trash", role: .destructive) {
                                confirmCertificateRemoval = true
                            }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .frame(minWidth: 44, minHeight: 44)
                    }
                } else {
                    Button("Import CA Certificate", systemImage: "square.and.arrow.down") {
                        isImportingTLSCertificate = true
                    }
                }
            }
        } header: {
            Text("TLS")
        } footer: {
            if allowInsecureTLS {
                Text("Only import the CA for this server. Supported formats include .crt, .pem and .cer.")
            }
        }
        .tint(.green)
    }

    private var openRouterSearchResults: [OpenRouterModel] {
        OpenRouterModelCatalogService.search(openRouterModels, matching: selectedModel)
    }

    private var selectedOpenRouterModel: OpenRouterModel? {
        let normalizedModel = selectedModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedModel.isEmpty else { return nil }
        return openRouterModels.first { $0.id.caseInsensitiveCompare(normalizedModel) == .orderedSame }
    }

    private var hasOpenRouterModelQuery: Bool {
        !selectedModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var canSave: Bool {
        !credentialReadFailed &&
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !selectedModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        (!effectiveAllowInsecureTLS || effectiveCustomCACertificateData != nil)
    }

    private func loadExistingServerData() {
        guard let server = editingServer else { return }

        name = server.name
        baseURL = server.baseURL
        selectedModel = server.selectedModel
        availableModels = server.availableModels
        selectedType = server.type
        selectedThinkingEffort = server.thinkingEffort
        if server.type == .openrouter {
            openRouterModels = server.availableModels.map { OpenRouterModel(id: $0) }
        }
        do {
            try server.migrateAPIKeyToKeychain()
            let credential = try server.storedCredential()
            apiKey = credential?.key(for: server) ?? ""
            hasUnmatchedCredential = credential != nil && apiKey.isEmpty
        } catch {
            credentialReadFailed = true
            presentSaveError(error)
        }
        allowInsecureTLS = server.allowInsecureTLS
        customCACertificateData = server.customCACertificateData
        customCACertificateName = server.customCACertificateName ?? ""
    }

    private func cancelRequests() {
        modelLoadTask?.cancel()
        modelLoadTask = nil
        saveTask?.cancel()
        saveTask = nil
    }

    private func handleRequestChange(_ newRequest: APIModelCatalogRequest) {
        guard let previousRequest, previousRequest != newRequest else { return }
        cancelRequests()
        trustedModelRequest = nil
        modelLoadMessage = ""
        let changedEndpoint = !previousRequest.hasSameEndpoint(as: newRequest)
        if !previousRequest.baseURL.isEmpty,
           changedEndpoint || (editingServer != nil && previousRequest.tlsPolicy != newRequest.tlsPolicy) {
            if !apiKey.isEmpty && editingServer != nil { hasUnmatchedCredential = true }
            apiKey = ""
        }
        if changedEndpoint {
            selectedModel = ""
            resetTLSConfigurationIfHidden()
            resetLoadedModelsForBaseURLChange()
            loadCachedModelsForCurrentConfiguration()
        }
        self.previousRequest = modelRequest
    }

    private func resetTLSConfigurationIfHidden() {
        guard !shouldShowTLSSection else { return }
        allowInsecureTLS = false
        customCACertificateData = nil
        customCACertificateName = ""
    }

    private func openOpenRouterModelSearch() {
        loadCachedModelsForCurrentConfiguration()
        // Start at the newest releases instead of filtering to the old model.
        openRouterModelSearchText = ""
        showOpenRouterModelSearch = true
    }

    private func useTypedOpenRouterModelID() {
        let normalizedModel = openRouterModelSearchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedModel.isEmpty else { return }

        selectedModel = normalizedModel
        showOpenRouterModelSearch = false
    }

    private func selectOpenRouterModelFromSearch(_ model: OpenRouterModel) {
        selectedModel = model.id
        openRouterModelSearchText = model.id
        showOpenRouterModelSearch = false
    }

    private func startSave(confirmedHTTPAPIKey: Bool = false) {
        guard canSave, !isSavingServer, !(isOpenRouter && isLoadingModels), previousRequest == modelRequest else { return }
        // A slow OpenAI catalog refresh should never block saving a valid selection.
        modelLoadTask?.cancel()
        modelLoadTask = nil
        saveTask = Task {
            defer { if !Task.isCancelled { saveTask = nil } }
            guard !Task.isCancelled else { return }
            await saveServer(confirmedHTTPAPIKey: confirmedHTTPAPIKey)
        }
    }

    @MainActor
    private func saveServer(confirmedHTTPAPIKey: Bool = false) async {
        let normalizedName = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxServerNameLength))
        let request = modelRequest
        let normalizedBaseURL = request.baseURL
        let normalizedModel = selectedModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedAPIKey = request.apiKey

        if effectiveAllowInsecureTLS && effectiveCustomCACertificateData == nil {
            showTLSConfigurationAlert = true
            return
        }

        if !confirmedHTTPAPIKey,
           selectedType.requiresHTTPAPIKeyConfirmation(baseURL: normalizedBaseURL, apiKey: normalizedAPIKey) {
            pendingHTTPAPIKeyWarningAction = .save
            showHTTPAPIKeyWarning = true
            return
        }

        guard await validateOpenRouterModelIfNeeded(request, modelID: normalizedModel),
              !Task.isCancelled, request == modelRequest,
              normalizedModel == selectedModel.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return
        }

        let modelsToPersist = isOpenRouter ? openRouterModels.map(\.id) : availableModels

        let requestedAPIKey = normalizedAPIKey.isEmpty ? nil : normalizedAPIKey

        do {
            if let server = editingServer {
                let previousCredential = try server.storedCredential()
                applyFormValues(
                    to: server,
                    name: normalizedName,
                    baseURL: normalizedBaseURL,
                    model: normalizedModel,
                    availableModels: modelsToPersist
                )

                do {
                    // Bind the new key to the edited destination. An unmatched key
                    // belongs to a different configuration restored under this UUID.
                    if requestedAPIKey != nil || (!hasUnmatchedCredential && previousCredential?.key(for: server) != nil) {
                        try server.setAPIKeyInKeychain(requestedAPIKey)
                    }
                    try modelContext.save()
                } catch {
                    let persistenceError = error
                    modelContext.rollback()
                    do {
                        try server.restoreCredential(previousCredential)
                    } catch {
                        presentSaveError(
                            persistenceError,
                            recoveryMessage: "The previous API key could not be restored: \(error.localizedDescription)"
                        )
                        return
                    }
                    throw persistenceError
                }
            } else {
                let newServer = APIServer(
                    name: normalizedName,
                    baseURL: normalizedBaseURL,
                    selectedModel: normalizedModel,
                    availableModels: modelsToPersist,
                    type: selectedType,
                    allowInsecureTLS: effectiveAllowInsecureTLS,
                    customCACertificateData: effectiveCustomCACertificateData,
                    customCACertificateName: effectiveCustomCACertificateName.isEmpty ? nil : effectiveCustomCACertificateName,
                    thinkingEffort: validatedEffort
                )

                modelContext.insert(newServer)
                do {
                    try modelContext.save()
                } catch {
                    modelContext.rollback()
                    throw error
                }

                if let requestedAPIKey {
                    do {
                        try newServer.setAPIKeyInKeychain(requestedAPIKey)
                    } catch {
                        let credentialError = error
                        modelContext.delete(newServer)
                        do {
                            try modelContext.save()
                        } catch {
                            presentSaveError(
                                credentialError,
                                recoveryMessage: "The incomplete server configuration could not be removed: \(error.localizedDescription)"
                            )
                            return
                        }
                        throw credentialError
                    }
                }
            }

            dismiss()
        } catch {
            presentSaveError(error)
        }
    }

    private func applyFormValues(
        to server: APIServer,
        name: String,
        baseURL: String,
        model: String,
        availableModels: [String]
    ) {
        server.name = name
        server.baseURL = baseURL
        server.selectedModel = model
        server.availableModels = availableModels
        server.type = selectedType
        server.allowInsecureTLS = effectiveAllowInsecureTLS
        server.customCACertificateData = effectiveCustomCACertificateData
        server.customCACertificateName = effectiveCustomCACertificateName.isEmpty
            ? nil
            : effectiveCustomCACertificateName
        server.thinkingEffort = validatedEffort
    }

    private func presentSaveError(_ error: Error, recoveryMessage: String? = nil) {
        serverSaveErrorMessage = [error.localizedDescription, recoveryMessage]
            .compactMap { $0 }
            .joined(separator: "\n\n")
        showServerSaveError = true
    }

    private func requestFetchModels() {
        let normalizedAPIKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if selectedType.requiresHTTPAPIKeyConfirmation(baseURL: baseURL, apiKey: normalizedAPIKey) {
            pendingHTTPAPIKeyWarningAction = .loadModels
            showHTTPAPIKeyWarning = true
            return
        }

        startModelLoad()
    }

    private func continuePendingHTTPAPIKeyAction() {
        let action = pendingHTTPAPIKeyWarningAction
        pendingHTTPAPIKeyWarningAction = nil

        switch action {
        case .save:
            startSave(confirmedHTTPAPIKey: true)
        case .loadModels:
            startModelLoad()
        case .none:
            break
        }
    }

    private func startModelLoad(selectFirstIfEmpty: Bool = true) {
        guard !isLoadingModels, !isSavingServer, previousRequest == modelRequest else { return }
        let request = modelRequest
        modelLoadMessage = ""
        modelLoadTask = Task {
            defer { if !Task.isCancelled { modelLoadTask = nil } }
            guard !Task.isCancelled, request == modelRequest else { return }
            do {
                if request.type == .openrouter {
                    try await loadOpenRouterModels(request)
                } else {
                    let metadata = try await request.fetchModels()
                    let models = metadata.map(\.id)
                    guard !Task.isCancelled, request == modelRequest else { return }
                    APIModelCatalogCache.storeOpenAIModels(models, for: request.type, baseURL: request.baseURL, metadata: metadata)
                    trustedModelRequest = request
                    availableModels = models
                    if selectFirstIfEmpty && selectedModel.isEmpty {
                        selectedModel = models.first ?? ""
                    }
                }
            } catch {
                guard !Task.isCancelled, request == modelRequest else { return }
                modelLoadMessage = error.localizedDescription
            }
        }
    }

    private func loadOpenRouterModels(_ request: APIModelCatalogRequest) async throws {
        let models = try await OpenRouterModelCatalogService.fetchModels(
            baseURL: request.baseURL, apiKey: request.apiKey, tlsPolicy: request.tlsPolicy
        )
        guard !Task.isCancelled, request == modelRequest else { throw CancellationError() }
        APIModelCatalogCache.storeOpenRouterModels(models, for: request.baseURL)
        openRouterModels = models
        trustedModelRequest = request
        availableModels = models.map(\.id)
        loadedOpenRouterModelsBaseURL = request.baseURL
        modelLoadMessage = "Loaded \(models.count) OpenRouter models."
    }

    private func validateOpenRouterModelIfNeeded(_ request: APIModelCatalogRequest, modelID: String) async -> Bool {
        guard request.type == .openrouter,
              OpenRouterModelCatalogService.requiresOfficialCatalogValidation(baseURL: request.baseURL) else {
            return true
        }

        // A missing ID can be a new release absent from the saved snapshot.
        if loadedOpenRouterModelsBaseURL != request.baseURL ||
            !OpenRouterModelCatalogService.containsModel(id: modelID, in: openRouterModels) {
            do {
                try await loadOpenRouterModels(request)
            } catch {
                guard !Task.isCancelled, request == modelRequest else { return false }
                openRouterModelAlertMessage = error.localizedDescription
                showOpenRouterModelAlert = true
                return false
            }
        }

        guard OpenRouterModelCatalogService.containsModel(id: modelID, in: openRouterModels) else {
            openRouterModelAlertMessage = "\"\(modelID)\" is not available in the official OpenRouter model catalog."
            showOpenRouterModelAlert = true
            return false
        }

        return true
    }

    private func resetLoadedModelsForBaseURLChange() {
        availableModels.removeAll()
        openRouterModels.removeAll()
        loadedOpenRouterModelsBaseURL = nil
        modelLoadMessage = ""
    }

    private func loadCachedModelsForCurrentConfiguration() {
        let normalizedBaseURL = selectedType.normalizedBaseURL(baseURL)
        guard !normalizedBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }

        if isOpenRouter {
            guard let cachedModels = APIModelCatalogCache.cachedOpenRouterModels(
                for: normalizedBaseURL, requireReasoningMetadata: true
            ) else {
                return
            }

            openRouterModels = cachedModels
            availableModels = cachedModels.map(\.id)
            loadedOpenRouterModelsBaseURL = APIType.openrouter.normalizedBaseURL(normalizedBaseURL)
            modelLoadMessage = "Loaded \(cachedModels.count) cached OpenRouter models."
            return
        }

        guard let cachedModels = APIModelCatalogCache.cachedOpenAIModels(
            for: selectedType,
            baseURL: normalizedBaseURL
        ) else {
            return
        }

        availableModels = cachedModels
    }

    private func handleTLSCertificateImport(_ result: Result<[URL], Error>) {
        do {
            let urls = try result.get()
            guard let url = urls.first else { return }

            let hasAccess = url.startAccessingSecurityScopedResource()
            defer {
                if hasAccess {
                    url.stopAccessingSecurityScopedResource()
                }
            }

            let data = try Data(contentsOf: url)
            guard !TLSCertificateDecoder.decodeCertificates(from: data).isEmpty else {
                throw TLSCertificateImportError.invalidCertificate
            }

            customCACertificateData = data
            customCACertificateName = url.lastPathComponent
        } catch {
            tlsImportErrorMessage = error.localizedDescription
            showTLSImportError = true
        }
    }
}

private enum TLSCertificateImportError: LocalizedError {
    case invalidCertificate

    var errorDescription: String? {
        switch self {
        case .invalidCertificate:
            return "The selected file is not a valid X.509 certificate (.crt/.pem/.cer)."
        }
    }
}

struct ModelLoadButton: View {
    let title: String
    let isLoading: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: "arrow.down.circle")
                if isLoading {
                    Spacer()
                    ProgressView()
                }
            }
        }
    }
}

// MARK: - Preview

#Preview("Add API Server") {
    CreateAPIServerView()
        .modelContainer(apiServerFormPreviewModelContainer)
        .environmentObject(APIManager())
}

#Preview("Edit OpenRouter Server") {
    CreateAPIServerViewEditPreviewHost()
        .modelContainer(apiServerFormPreviewModelContainer)
        .environmentObject(APIManager())
}

@MainActor
private let apiServerFormPreviewModelContainer: ModelContainer = {
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let container = try! ModelContainer(for: APIServer.self, configurations: config)
    let context = container.mainContext

    context.insert(
        APIServer(
            name: "OpenRouter Preview",
            baseURL: "https://openrouter.ai",
            selectedModel: "z-ai/glm-4.5-air:free",
            availableModels: [
                "z-ai/glm-4.5",
                "z-ai/glm-4.5-air:free",
                "openai/gpt-4o-mini"
            ],
            type: .openrouter,
            isOnline: true,
            apiKey: "sk-preview"
        )
    )
    try? context.save()

    return container
}()

private struct CreateAPIServerViewEditPreviewHost: View {
    @Query private var servers: [APIServer]

    var body: some View {
        if let server = servers.first {
            CreateAPIServerView(editingServer: server)
        } else {
            Text("No preview server")
        }
    }
}
