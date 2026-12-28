import SwiftUI
import SwiftData
import UIKit

struct WallpaperEditorResult {
    let image: UIImage
    let blurEnabled: Bool
    let blurRadius: Double
    let tintOpacity: Double
}

extension ChatAppearanceSnapshot {
    mutating func setWallpaper(_ result: WallpaperEditorResult?, path: String) {
        wallpaperPath = path
        wallpaperBlurEnabled = result?.blurEnabled ?? ChatAppearanceDefaults.wallpaperBlurEnabled
        wallpaperBlurRadius = result?.blurRadius ?? ChatAppearanceDefaults.wallpaperBlurRadius
        wallpaperTintOpacity = result?.tintOpacity ?? ChatAppearanceDefaults.wallpaperTintOpacity
    }
}

struct ChatAppearanceSettingsView: View {
    let botID: UUID?
    let botName: String?
    let chatID: String?

    @Environment(PrivateChatAccess.self) private var privateChatAccess: PrivateChatAccess?
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \BotModel.name) private var bots: [BotModel]
    @Query private var folders: [ChatFolder]
    @AppStorage(ChatAppearanceStorageKeys.appearanceRevision) private var revision = 0
    @AppStorage(ChatAppearanceStorageKeys.snowEnabled) private var snowEnabled = ChatAppearanceDefaults.snowEnabled

    @State private var selectedScope: ChatAppearanceScopeKind
    @State private var appearance: ChatAppearanceSnapshot
    @State private var presets: [ChatAppearancePreset] = []
    @State private var lastLoadedRevision: Int?
    @State private var selectedID: UUID?
    @State private var assignedCharacters: [UUID: Set<UUID>] = [:]
    @State private var showResetConfirmation = false
    @State private var creatingTheme = false

    init(botID: UUID? = nil, botName: String? = nil, chatID: String? = nil) {
        self.botID = botID
        self.botName = botName
        self.chatID = chatID

        let preferredScope = ChatAppearanceStore.preferredScope(botID: botID, chatID: chatID)
        _selectedScope = State(initialValue: preferredScope)
        _appearance = State(
            initialValue: ChatAppearanceStore.snapshot(
                for: preferredScope,
                botID: botID,
                chatID: chatID
            )
        )
    }

    var body: some View {
        let visibleBots = bots.filter {
            PrivateChatVisibility.canAccess(botID: $0.id, folders: folders, isUnlocked: privateChatAccess?.isUnlocked == true)
        }
        let characters = assignedCharacters.mapValues { ids in visibleBots.filter { ids.contains($0.id) } }
        let themes = PrivateChatVisibility.visibleThemes(from: presets, folders: folders,
                                                         isUnlocked: privateChatAccess?.isUnlocked == true)
        ChatAppearanceForm(
            appearance: Binding(get: { appearance }, set: saveAppearance),
            botName: botName,
            showsChunkTime: true
        ) {
            if availableScopes.count > 1 {
                Section {
                    Picker("Apply to", selection: $selectedScope) {
                        ForEach(availableScopes) { scope in Text(scope.title).tag(scope) }
                    }
                    .pickerStyle(.segmented)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
        } themeActions: {
            Section {
                ChatThemeCarousel(presets: themes, selectedID: selectedID, charactersByPreset: characters,
                                  onSelect: applyPreset, onCreate: { creatingTheme = true },
                                  onDelete: { presets = ChatAppearancePresetStore.delete($0) })
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)

                NavigationLink {
                    ChatThemesView(
                        presets: $presets, selectedID: selectedID, charactersByPreset: characters,
                        currentAppearance: appearance, onCreate: createPreset, onApply: applyPreset
                    )
                } label: {
                    LabeledContent {
                        Text(themes.count, format: .number)
                    } label: {
                        Label("Chat Themes", systemImage: "swatchpalette")
                    }
                }
                .accessibilityIdentifier("appearance.chatThemes")
            }

            Section("All Chats") {
                Toggle("Falling Snow", systemImage: "snowflake", isOn: $snowEnabled)
            }
        }
        .navigationTitle("Chat Appearance")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Reset") { showResetConfirmation = true }
            }
        }
        .alert(resetConfirmationTitle, isPresented: $showResetConfirmation) {
            Button("Reset", role: .destructive) {
                ChatAppearanceStore.reset(scope: selectedScope, botID: botID, chatID: chatID)
                reload()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text(resetConfirmationMessage)
        }
        .sheet(isPresented: $creatingTheme) {
            ChatThemeEditorView(appearance: appearance, onSave: createPreset)
        }
        .onAppear {
            ChatAppearanceStore.migrateLegacyWallpaperIfNeeded()
            ChatAppearancePresetStore.migrateCharacterThemesIfNeeded(for: bots)
            reload()
        }
        .onChange(of: selectedScope) { reload() }
        .onChange(of: revision) {
            if lastLoadedRevision != revision { reload() }
        }
        .onChange(of: bots.map(\.id)) { reload() }
    }

    private var availableScopes: [ChatAppearanceScopeKind] {
        ChatAppearanceStore.availableScopes(botID: botID, chatID: chatID)
    }

    private var resetConfirmationTitle: String {
        "Reset \(selectedScope.title)?"
    }

    private var resetConfirmationMessage: String {
        switch selectedScope {
        case .global:
            return "This will reset the global chat style and remove the global wallpaper."
        case .bot:
            let name = botName ?? "this bot"
            return "This will remove the custom style for \(name) and fall back to the global style."
        case .chat:
            return "This will remove the custom style for this chat and fall back to the bot or global style."
        }
    }

    private func reload() {
        lastLoadedRevision = revision
        presets = ChatAppearancePresetStore.load()
        appearance = ChatAppearanceStore.snapshot(for: selectedScope, botID: botID, chatID: chatID)
        selectedID = ChatAppearancePresetStore.selectedPresetID(for: selectedScope, botID: botID, chatID: chatID)
        assignedCharacters = ChatAppearancePresetStore.characterIDsByPreset(for: bots.map(\.id), context: modelContext, currentChatID: chatID)
    }

    private func saveAppearance(_ next: ChatAppearanceSnapshot) {
        guard next != appearance else { return }
        let wasUsingTheme = selectedID != nil
        appearance = next
        selectedID = nil
        ChatAppearanceStore.save(next, to: selectedScope, botID: botID, chatID: chatID)
        if wasUsingTheme {
            assignedCharacters = ChatAppearancePresetStore.characterIDsByPreset(for: bots.map(\.id), context: modelContext, currentChatID: chatID)
        }
        // Slider changes already updated the live style. The library only needs a refresh for external edits.
        lastLoadedRevision = revision
    }

    private func createPreset(_ name: String, _ snapshot: ChatAppearanceSnapshot) {
        presets = ChatAppearancePresetStore.savePreset(named: name, appearance: snapshot)
        if let saved = presets.first { applyPreset(saved) }
    }

    private func applyPreset(_ preset: ChatAppearancePreset) {
        ChatAppearancePresetStore.apply(preset, to: selectedScope, botID: botID, chatID: chatID)
        reload()
    }
}

struct ChatAppearanceForm<Header: View, ThemeActions: View>: View {
    @Binding var appearance: ChatAppearanceSnapshot
    var botName: String?
    var wallpaperOverride: UIImage?
    var showsChunkTime = false
    var onSetWallpaper: ((WallpaperEditorResult?) -> Void)?
    var onDeleteTheme: (() -> Void)?
    @ViewBuilder var header: Header
    @ViewBuilder var themeActions: ThemeActions

    @State private var loadedWallpaper: (path: String, image: UIImage?)?

    private var wallpaperImage: UIImage? {
        wallpaperOverride ?? (loadedWallpaper?.path == appearance.wallpaperPath ? loadedWallpaper?.image : nil)
    }

    var body: some View {
        Form {
            header
            Section {
                ChatAppearancePreview(appearance: appearance, wallpaperImage: wallpaperImage, botName: botName)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            .listSectionSpacing(6)

            themeActions

            Section("Style") {
                NavigationLink {
                    BubbleAppearanceEditor(
                        title: "Your Messages",
                        sampleText: ChatAppearancePreview.userMessage,
                        isUser: true,
                        material: appearance.messageMaterial,
                        color: userBubbleColorBinding,
                        transparent: $appearance.userBubbleTransparent,
                        widthRatio: $appearance.userMessageBubbleWidthRatio,
                        fullWidth: $appearance.userMessageFullWidth,
                        cornerRadius: $appearance.userMessageBubbleCornerRadius
                    )
                } label: {
                    BubbleAppearanceSummaryRow(
                        title: "Your messages",
                        widthRatio: appearance.clampedUserMessageBubbleWidthRatio,
                        cornerRadius: appearance.clampedUserMessageBubbleCornerRadius,
                        fullWidth: appearance.usesFullWidthLayout(isUser: true),
                        color: userBubbleColorBinding.wrappedValue,
                        isTransparent: appearance.userBubbleTransparent
                    )
                }

                NavigationLink {
                    BubbleAppearanceEditor(
                        title: "Bot Messages",
                        sampleText: ChatAppearancePreview.botMessage,
                        isUser: false,
                        material: appearance.messageMaterial,
                        color: botBubbleColorBinding,
                        transparent: $appearance.botBubbleTransparent,
                        widthRatio: $appearance.botMessageBubbleWidthRatio,
                        fullWidth: $appearance.botMessageFullWidth,
                        cornerRadius: $appearance.botMessageBubbleCornerRadius
                    )
                } label: {
                    BubbleAppearanceSummaryRow(
                        title: "Bot messages",
                        widthRatio: appearance.clampedBotMessageBubbleWidthRatio,
                        cornerRadius: appearance.clampedBotMessageBubbleCornerRadius,
                        fullWidth: appearance.usesFullWidthLayout(isUser: false),
                        color: botBubbleColorBinding.wrappedValue,
                        isTransparent: appearance.botBubbleTransparent
                    )
                }
            }

            Section {
                Picker("Messages", selection: $appearance.messageMaterial) {
                    ForEach(ChatSurfaceMaterial.allCases) { material in
                        Text(material.title).tag(material)
                    }
                }

                Picker("Notifications", selection: $appearance.notificationMaterial) {
                    ForEach(ChatSurfaceMaterial.allCases) { material in
                        Text(material.title).tag(material)
                    }
                }
            } header: {
                Text("Materials")
            } footer: {
                Text("Message material applies when Transparent is turned off for a bubble.")
            }

            if let onSetWallpaper {
                ThemeWallpaperSection(
                    image: wallpaperImage,
                    appearance: appearance,
                    isLoading: !appearance.wallpaperPath.isEmpty && loadedWallpaper?.path != appearance.wallpaperPath,
                    onChange: onSetWallpaper
                )
            }

            Section("Streaming") {
                Toggle("Fade In Streaming Text", isOn: $appearance.messageTextFadeInEnabled)
                if showsChunkTime {
                    ChatChunkTimeRow(appearance: appearance)
                }
            }
            if let onDeleteTheme {
                Section {
                    Button(role: .destructive, action: onDeleteTheme) {
                        Label("Delete Theme", systemImage: "trash")
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("themeEditor.delete")
                }
            }
        }
        .task(id: appearance.wallpaperPath) {
            let path = appearance.wallpaperPath
            let image = await ChatWallpaperStore.loadImageForDisplay(from: path)
            if !Task.isCancelled { loadedWallpaper = (path, image) }
        }
    }

    private var userBubbleColorBinding: Binding<Color> {
        Binding(
            get: {
                ChatAppearanceColor.makeColor(
                    red: appearance.userBubbleRed,
                    green: appearance.userBubbleGreen,
                    blue: appearance.userBubbleBlue,
                    opacity: appearance.userBubbleOpacity
                )
            },
            set: { newColor in
                let rgba = ChatAppearanceColor.rgbaComponents(for: newColor)
                var snapshot = appearance
                snapshot.userBubbleRed = rgba.red
                snapshot.userBubbleGreen = rgba.green
                snapshot.userBubbleBlue = rgba.blue
                snapshot.userBubbleOpacity = rgba.alpha
                appearance = snapshot
            }
        )
    }

    private var botBubbleColorBinding: Binding<Color> {
        Binding(
            get: {
                ChatAppearanceColor.makeColor(
                    red: appearance.botBubbleRed,
                    green: appearance.botBubbleGreen,
                    blue: appearance.botBubbleBlue,
                    opacity: appearance.botBubbleOpacity
                )
            },
            set: { newColor in
                let rgba = ChatAppearanceColor.rgbaComponents(for: newColor)
                var snapshot = appearance
                snapshot.botBubbleRed = rgba.red
                snapshot.botBubbleGreen = rgba.green
                snapshot.botBubbleBlue = rgba.blue
                snapshot.botBubbleOpacity = rgba.alpha
                appearance = snapshot
            }
        )
    }
}

private struct BubbleAppearanceSummaryRow: View {
    let title: String
    let widthRatio: Double
    let cornerRadius: Double
    let fullWidth: Bool
    let color: Color
    let isTransparent: Bool

    private var subtitle: String {
        if fullWidth { return "Full-Width Text" }
        let summary = "\(Int((widthRatio * 100).rounded()))% width, \(Int(cornerRadius)) pt radius"
        return isTransparent ? "Transparent, \(summary)" : summary
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if fullWidth {
                    Image(systemName: "text.alignleft")
                        .foregroundStyle(.secondary)
                } else {
                    Circle()
                        .fill(isTransparent ? Color.clear : color)
                    Circle()
                        .stroke(Color.primary.opacity(isTransparent ? 0.2 : 0.08), lineWidth: 1)
                    if isTransparent {
                        Image(systemName: "circle.slash")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: 32, height: 32)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct BubbleAppearanceEditor: View {
    let title: String
    let sampleText: String
    let isUser: Bool
    let material: ChatSurfaceMaterial
    @Binding var color: Color
    @Binding var transparent: Bool
    @Binding var widthRatio: Double
    @Binding var fullWidth: Bool
    @Binding var cornerRadius: Double
    @State private var previewAvailableWidth: CGFloat = 280

    var body: some View {
        let appearance = previewAppearance
        Form {
            Section("Preview") {
                ChatAppearancePreviewRow(
                    text: sampleText,
                    isUser: isUser,
                    availableWidth: previewAvailableWidth
                )
                .environment(\.chatAppearance, appearance)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                    previewAvailableWidth = max(1, width)
                }
            }

            Section("Bubble") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Width")
                        Spacer()
                        Text(widthRatio, format: .percent.precision(.fractionLength(0)))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }

                    Slider(value: $widthRatio, in: 0.45...1.0, step: 0.01)
                        .accessibilityLabel("Width")
                        .accessibilityValue(Text(widthRatio, format: .percent.precision(.fractionLength(0))))
                }

                if widthRatio >= 1 {
                    Toggle("Full-Width Text", isOn: $fullWidth)
                }

                if !appearance.usesFullWidthLayout(isUser: isUser) {
                    Toggle("Transparent", isOn: $transparent)

                    if !transparent {
                        ColorPicker("Color", selection: $color, supportsOpacity: true)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Corner Radius")
                            Spacer()
                            Text("\(Int(cornerRadius)) pt")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }

                        Slider(
                            value: $cornerRadius,
                            in: ChatAppearanceDefaults.minMessageBubbleCornerRadius...ChatAppearanceDefaults.maxMessageBubbleCornerRadius,
                            step: 1
                        )
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var previewAppearance: ChatAppearanceSnapshot {
        var snapshot = ChatAppearanceSnapshot.defaultValue
        let rgba = ChatAppearanceColor.rgbaComponents(for: color)
        snapshot.messageMaterial = material
        if isUser {
            snapshot.userBubbleRed = rgba.red
            snapshot.userBubbleGreen = rgba.green
            snapshot.userBubbleBlue = rgba.blue
            snapshot.userBubbleOpacity = rgba.alpha
            snapshot.userBubbleTransparent = transparent
            snapshot.userMessageBubbleWidthRatio = widthRatio
            snapshot.userMessageFullWidth = fullWidth
            snapshot.userMessageBubbleCornerRadius = cornerRadius
        } else {
            snapshot.botBubbleRed = rgba.red
            snapshot.botBubbleGreen = rgba.green
            snapshot.botBubbleBlue = rgba.blue
            snapshot.botBubbleOpacity = rgba.alpha
            snapshot.botBubbleTransparent = transparent
            snapshot.botMessageBubbleWidthRatio = widthRatio
            snapshot.botMessageFullWidth = fullWidth
            snapshot.botMessageBubbleCornerRadius = cornerRadius
        }
        return snapshot
    }
}

struct WallpaperImageEditorView: View {
    let onRemove: (() -> Void)?
    let onApply: (WallpaperEditorResult) -> Void

    @State private var choosingPhoto = false
    @State private var crop: ImageCrop
    @State private var blurEnabled: Bool
    @State private var blurRadius: Double
    @State private var tintOpacity: Double

    init(
        image: UIImage,
        initialBlurEnabled: Bool,
        initialBlurRadius: Double,
        initialTintOpacity: Double,
        onRemove: (() -> Void)?,
        onApply: @escaping (WallpaperEditorResult) -> Void
    ) {
        _crop = State(initialValue: ImageCrop(image: image, target: .wallpaper))
        _blurEnabled = State(initialValue: initialBlurEnabled)
        _blurRadius = State(initialValue: initialBlurRadius)
        _tintOpacity = State(initialValue: ChatAppearanceDefaults.clampedWallpaperTintOpacity(initialTintOpacity))
        self.onRemove = onRemove
        self.onApply = onApply
    }

    var body: some View {
        ImageCropEditor(
            crop: $crop,
            blurRadius: blurEnabled ? CGFloat(ChatAppearanceDefaults.clampedWallpaperBlurRadius(blurRadius)) : 0,
            tintOpacity: ChatAppearanceDefaults.clampedWallpaperTintOpacity(tintOpacity),
            onReset: resetFilters
        ) {
            blurControls
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Wallpaper Options", systemImage: "ellipsis") {
                    Button("Choose Another Photo", systemImage: "photo.on.rectangle") {
                        choosingPhoto = true
                    }
                    if let onRemove {
                        Button("Remove Wallpaper", systemImage: "trash", role: .destructive, action: onRemove)
                    }
                }
                .accessibilityIdentifier("wallpaperEditor.options")
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Use Wallpaper", systemImage: "checkmark") {
                    onApply(
                        WallpaperEditorResult(
                            image: crop.renderedImage(),
                            blurEnabled: blurEnabled,
                            blurRadius: ChatAppearanceDefaults.clampedWallpaperBlurRadius(blurRadius),
                            tintOpacity: ChatAppearanceDefaults.clampedWallpaperTintOpacity(tintOpacity)
                        )
                    )
                }
                .fontWeight(.semibold)
            }
        }
        .modifier(WallpaperPhotoPicker(isPresented: $choosingPhoto) { image in
            crop = ImageCrop(image: image, target: .wallpaper)
        })
    }

    private var blurControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Blur Wallpaper", isOn: $blurEnabled)

            if blurEnabled {
                HStack {
                    Text("Blur intensity")
                    Spacer()
                    Text("\(Int(ChatAppearanceDefaults.clampedWallpaperBlurRadius(blurRadius)))")
                        .foregroundStyle(.secondary)
                }
                Slider(
                    value: $blurRadius,
                    in: ChatAppearanceDefaults.minWallpaperBlurRadius...ChatAppearanceDefaults.maxWallpaperBlurRadius,
                    step: 1
                )
            }

            HStack {
                Text("Darken wallpaper")
                Spacer()
                Text("\(Int(ChatAppearanceDefaults.clampedWallpaperTintOpacity(tintOpacity) * 100))%")
                    .foregroundStyle(.secondary)
            }
            Slider(
                value: $tintOpacity,
                in: ChatAppearanceDefaults.minWallpaperTintOpacity...ChatAppearanceDefaults.maxWallpaperTintOpacity,
                step: 0.01
            )
        }
        .padding(.horizontal, 6)
    }

    private func resetFilters() {
        blurEnabled = false
        blurRadius = ChatAppearanceDefaults.wallpaperBlurRadius
        tintOpacity = ChatAppearanceDefaults.wallpaperTintOpacity
    }
}

#Preview {
    NavigationStack {
        ChatAppearanceSettingsView()
    }
    .modelContainer(for: [BotModel.self, ChatFolder.self], inMemory: true)
}
