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
                ChatThemeCarousel(presets: presets, selectedID: selectedID, charactersByPreset: characters,
                                  onSelect: applyPreset, onCreate: { creatingTheme = true })
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)

                NavigationLink {
                    ChatThemesView(
                        presets: $presets, selectedID: selectedID, charactersByPreset: characters,
                        currentAppearance: appearance, onCreate: createPreset, onApply: applyPreset
                    )
                } label: {
                    LabeledContent {
                        Text(presets.count, format: .number)
                    } label: {
                        Label("Chat Themes", systemImage: "swatchpalette")
                    }
                }
                .accessibilityIdentifier("appearance.chatThemes")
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

    @Environment(\.colorScheme) private var colorScheme

    @State private var choosingPhoto = false
    @State private var workingImage: UIImage
    @State private var rotationQuarterTurns: Int = 0
    @State private var isMirrored: Bool = false
    @State private var zoomScale: CGFloat = 1
    @State private var committedZoomScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var committedOffset: CGSize = .zero
    @State private var canvasSize: CGSize = .zero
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
        _workingImage = State(initialValue: image.normalizedForWallpaperEditing())
        _blurEnabled = State(initialValue: initialBlurEnabled)
        _blurRadius = State(initialValue: initialBlurRadius)
        _tintOpacity = State(initialValue: ChatAppearanceDefaults.clampedWallpaperTintOpacity(initialTintOpacity))
        self.onRemove = onRemove
        self.onApply = onApply
    }

    var body: some View {
        GeometryReader { proxy in
            let resolvedCanvasSize = editorCanvasSize(in: proxy.size)

            VStack(spacing: 18) {
                Spacer(minLength: 8)
                editorCanvas(size: resolvedCanvasSize)
                blurControls
                transformControls
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 20)
        .background(editorBackground.ignoresSafeArea())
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
                            image: renderWallpaper(),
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
            workingImage = image
            resetFraming()
        })
    }

    private func editorCanvas(size: CGSize) -> some View {
        let baseSize = baseDisplaySize(for: workingImage.size, canvasSize: size)

        return VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(canvasBackground)

                Image(uiImage: workingImage)
                    .resizable()
                    .frame(width: baseSize.width, height: baseSize.height)
                    .scaleEffect(x: isMirrored ? -1 : 1, y: 1, anchor: .center)
                    .rotationEffect(.degrees(Double(rotationQuarterTurns) * 90))
                    .scaleEffect(zoomScale, anchor: .center)
                    .offset(offset)
                    .blur(radius: blurEnabled ? CGFloat(ChatAppearanceDefaults.clampedWallpaperBlurRadius(blurRadius)) : 0)

                Color.black
                    .opacity(ChatAppearanceDefaults.clampedWallpaperTintOpacity(tintOpacity))

                cropGuidesOverlay(size: size)
                    .frame(width: size.width, height: size.height)
                    .allowsHitTesting(false)
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(canvasBorder, lineWidth: 1)
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Wallpaper preview")
            .accessibilityIdentifier("wallpaperEditor.canvas")
            .contentShape(Rectangle())
            .gesture(dragGesture(canvasSize: size))
            .simultaneousGesture(magnificationGesture(canvasSize: size))
            .onAppear {
                canvasSize = size
            }
            .onChange(of: size) { _, newValue in
                canvasSize = newValue
                committedOffset = clampedOffset(committedOffset, canvasSize: newValue)
                offset = committedOffset
            }

            Text("Drag to reposition and pinch to zoom")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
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

    private var transformControls: some View {
        HStack(spacing: 12) {
            controlButton(title: "Rotate Left", icon: "rotate.left") {
                rotate(clockwise: false)
            }
            controlButton(title: "Mirror", icon: "arrow.left.and.right.righttriangle.left.righttriangle.right") {
                mirror()
            }
            controlButton(title: "Reset", icon: "arrow.counterclockwise") {
                resetTransform()
            }
        }
    }

    private func controlButton(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity)
                .background(controlBackground)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func dragGesture(canvasSize: CGSize) -> some Gesture {
        DragGesture()
            .onChanged { value in
                let proposed = CGSize(
                    width: committedOffset.width + value.translation.width,
                    height: committedOffset.height + value.translation.height
                )
                offset = clampedOffset(proposed, canvasSize: canvasSize)
            }
            .onEnded { _ in
                committedOffset = clampedOffset(offset, canvasSize: canvasSize)
                offset = committedOffset
            }
    }

    private func magnificationGesture(canvasSize: CGSize) -> some Gesture {
        MagnificationGesture()
            .onChanged { value in
                zoomScale = min(max(committedZoomScale * value, 1), 6)
                offset = clampedOffset(offset, canvasSize: canvasSize)
            }
            .onEnded { _ in
                committedZoomScale = zoomScale
                committedOffset = clampedOffset(offset, canvasSize: canvasSize)
                offset = committedOffset
            }
    }

    private func cropGuidesOverlay(size: CGSize) -> some View {
        ZStack {
            Path { path in
                let thirdX = size.width / 3
                let thirdY = size.height / 3

                path.move(to: CGPoint(x: thirdX, y: 0))
                path.addLine(to: CGPoint(x: thirdX, y: size.height))
                path.move(to: CGPoint(x: thirdX * 2, y: 0))
                path.addLine(to: CGPoint(x: thirdX * 2, y: size.height))

                path.move(to: CGPoint(x: 0, y: thirdY))
                path.addLine(to: CGPoint(x: size.width, y: thirdY))
                path.move(to: CGPoint(x: 0, y: thirdY * 2))
                path.addLine(to: CGPoint(x: size.width, y: thirdY * 2))
            }
            .stroke(Color.white.opacity(0.25), lineWidth: 0.9)

            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.5), lineWidth: 1.2)
        }
    }

    private var editorBackground: Color {
        Color(.systemBackground)
    }

    private var canvasBackground: Color {
        colorScheme == .light ? Color(.secondarySystemGroupedBackground) : Color.white.opacity(0.06)
    }

    private var canvasBorder: Color {
        colorScheme == .light ? Color.primary.opacity(0.16) : Color.white.opacity(0.32)
    }

    private var controlBackground: Color {
        colorScheme == .light ? Color(.secondarySystemFill) : Color.white.opacity(0.1)
    }

    private func editorCanvasSize(in availableSize: CGSize) -> CGSize {
        let targetAspect: CGFloat = 9.0 / 16.0
        var width = min(availableSize.width - 40, 360)
        var height = width / targetAspect

        let maxHeight = max(280, availableSize.height * 0.56)
        if height > maxHeight {
            height = maxHeight
            width = height * targetAspect
        }

        return CGSize(width: max(220, width), height: max(300, height))
    }

    private func baseDisplaySize(for imageSize: CGSize, canvasSize: CGSize) -> CGSize {
        guard imageSize.width > 0, imageSize.height > 0 else {
            return canvasSize
        }
        let scale = max(canvasSize.width / imageSize.width, canvasSize.height / imageSize.height)
        return CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    }

    private func clampedOffset(_ proposed: CGSize, canvasSize: CGSize) -> CGSize {
        let baseSize = baseDisplaySize(for: workingImage.size, canvasSize: canvasSize)
        let orientedBase = orientedBaseSize(from: baseSize)
        let displayedSize = CGSize(
            width: orientedBase.width * zoomScale,
            height: orientedBase.height * zoomScale
        )
        let maxX = max(0, (displayedSize.width - canvasSize.width) / 2)
        let maxY = max(0, (displayedSize.height - canvasSize.height) / 2)
        return CGSize(
            width: min(max(proposed.width, -maxX), maxX),
            height: min(max(proposed.height, -maxY), maxY)
        )
    }

    private func renderWallpaper() -> UIImage {
        let sourceCanvasSize = canvasSize == .zero ? CGSize(width: 360, height: 640) : canvasSize
        let outputSize = CGSize(width: 1440, height: 2560)
        let baseSize = baseDisplaySize(for: workingImage.size, canvasSize: sourceCanvasSize)

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: outputSize, format: format).image { context in
            let cg = context.cgContext
            let scale = outputSize.width / sourceCanvasSize.width

            cg.translateBy(x: outputSize.width / 2, y: outputSize.height / 2)
            cg.scaleBy(x: scale, y: scale)
            cg.translateBy(x: offset.width, y: offset.height)
            cg.scaleBy(x: zoomScale, y: zoomScale)
            cg.rotate(by: CGFloat(rotationQuarterTurns) * (.pi / 2))
            cg.scaleBy(x: isMirrored ? -1 : 1, y: 1)

            let drawRect = CGRect(
                x: -baseSize.width / 2,
                y: -baseSize.height / 2,
                width: baseSize.width,
                height: baseSize.height
            )
            workingImage.draw(in: drawRect)
        }
    }

    private func rotate(clockwise: Bool) {
        let sourceOffset = committedOffset
        rotationQuarterTurns = (rotationQuarterTurns + (clockwise ? 1 : 3)) % 4
        let rotatedOffset = CGSize(
            width: clockwise ? -sourceOffset.height : sourceOffset.height,
            height: clockwise ? sourceOffset.width : -sourceOffset.width
        )
        committedOffset = clampedOffset(rotatedOffset, canvasSize: canvasSize)
        offset = committedOffset
    }

    private func mirror() {
        isMirrored.toggle()
        let mirroredOffset = CGSize(width: -committedOffset.width, height: committedOffset.height)
        committedOffset = clampedOffset(mirroredOffset, canvasSize: canvasSize)
        offset = committedOffset
    }

    private func resetFraming() {
        rotationQuarterTurns = 0
        isMirrored = false
        zoomScale = 1
        committedZoomScale = 1
        offset = .zero
        committedOffset = .zero
    }

    private func resetTransform() {
        resetFraming()
        blurEnabled = false
        blurRadius = ChatAppearanceDefaults.wallpaperBlurRadius
        tintOpacity = ChatAppearanceDefaults.wallpaperTintOpacity
    }

    private func orientedBaseSize(from baseSize: CGSize) -> CGSize {
        if rotationQuarterTurns.isMultiple(of: 2) {
            return baseSize
        }
        return CGSize(width: baseSize.height, height: baseSize.width)
    }
}

extension UIImage {
    func normalizedForWallpaperEditing() -> UIImage {
        guard imageOrientation != .up else { return self }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = scale
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            self.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

#Preview {
    NavigationStack {
        ChatAppearanceSettingsView()
    }
    .modelContainer(for: [BotModel.self, ChatFolder.self], inMemory: true)
}
