import PhotosUI
import SwiftData
import SwiftUI

// The row participates in the list's native scrolling. Its portrait is drawn
// outside the section mask so it can reach both edges and the status bar.
struct CharacterAvatarSpace: View {
    let name: String
    let motion: CharacterAvatarScroll
    let hasPhoto: Bool

    var body: some View {
        // Measure the real caption to leave room for wrapped names and Dynamic Type.
        AvatarCaption(name: name)
            .padding(.horizontal, 31)
            .hidden()
            .padding(.top, 145)
            .padding(.bottom, 20)
            .overlay {
                if hasPhoto && !motion.revealed {
                    Button {
                        motion.move(to: true)
                    } label: {
                        Color.clear.contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Expand profile photo")
                    .accessibilityIdentifier("character.avatar")
                }
            }
            .background(CharacterAvatarScrollMarker(motion: motion, hasPhoto: hasPhoto))
    }
}

private struct AvatarCaption: View {
    let name: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name)
                .font(.title.bold())
                .lineLimit(2)
                .minimumScaleFactor(0.78)
            Text("Character profile")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CharacterAvatarHeader: ViewModifier {
    let bot: Bot
    let model: BotModel?
    let motion: CharacterAvatarScroll

    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.layoutDirection) private var layout
    @GestureState(resetTransaction: Transaction(animation: .snappy(duration: 0.26)))
    private var translation: CGFloat = 0

    @State private var avatars = CharacterAvatars(current: nil)
    @State private var page = 0
    @State private var showingViewer = false
    @State private var pickingPhoto = false
    @State private var selection: PhotosPickerItem?
    @State private var showError = false
    @State private var confirmingDelete = false

    private var expanded: Bool { motion.revealed }

    func body(content: Content) -> some View {
        content
            .onAppear(perform: load)
            .onScrollPhaseChange { _, phase in
                if phase == .idle { motion.settled() }
            }
            .simultaneousGesture(swipePhoto, isEnabled: expanded && avatars.photos.count > 1)
            .simultaneousGesture(
                SpatialTapGesture(coordinateSpace: .global).onEnded { tap in
                    if motion.acceptsPhotoTap(at: tap.location) { showingViewer = true }
                },
                isEnabled: expanded
            )
            .onChange(of: expanded) { _, open in
                if !open { page = 0 }
            }
            .overlay {
                AvatarSurface(
                    motion: motion, name: bot.name, symbol: bot.avatarSystemName,
                    photos: avatars.photos, page: $page, direction: direction,
                    pagePosition: CGFloat(page) - direction * translation / max(1, motion.width),
                    showPhoto: { showingViewer = true },
                    addPhoto: model == nil ? nil : { pickingPhoto = true }
                )
                .ignoresSafeArea(edges: .top)
            }
            .photosPicker(isPresented: $pickingPhoto, selection: $selection, matching: .images)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                if avatars.photos.count > 1 {
                    ToolbarItem(placement: .principal) {
                        AvatarPageIndicator(count: avatars.photos.count, page: page, motion: motion)
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
            }
            .modifier(AvatarPhotoEditor(
                selection: $selection,
                data: Binding(get: { avatars.photos.first }, set: { photo in
                    if let photo { makeCurrent(photo) }
                }),
                dismissKeyboard: {}
            ))
            .fullScreenCover(isPresented: $showingViewer) {
                viewer
                    .alert("Couldn’t Update Profile Photos", isPresented: $showError) {
                        Button("OK", role: .cancel) {}
                    }
            }
            .alert("Couldn’t Update Profile Photos", isPresented: $showError) {
                Button("OK", role: .cancel) {}
            }
    }

    private var direction: CGFloat { layout == .rightToLeft ? -1 : 1 }

    private var swipePhoto: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($translation) { value, offset, _ in
                let drag = value.translation
                guard !reduceMotion, motion.contains(value.startLocation), abs(drag.width) > abs(drag.height) else { return }
                let adjacent = page + (drag.width * direction < 0 ? 1 : -1)
                offset = drag.width * (avatars.photos.indices.contains(adjacent) ? 1 : 0.18)
            }
            .onEnded { value in
                let drag = value.translation
                guard motion.contains(value.startLocation), abs(drag.width) > abs(drag.height),
                      abs(value.predictedEndTranslation.width) > motion.width * 0.28 else { return }
                let next = page + (drag.width * direction < 0 ? 1 : -1)
                guard avatars.photos.indices.contains(next) else { return }
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.26)) {
                    page = next
                }
            }
    }

    private func load() {
        do {
            avatars = try model.map { try CharacterAvatars(bot: $0) } ?? CharacterAvatars(current: bot.avatarData)
        } catch {
            avatars = CharacterAvatars(current: model?.avatarData)
            showError = true
        }
        page = min(page, max(0, avatars.photos.count - 1))
    }

    private func makeCurrent(_ photo: Data) {
        var next = avatars
        next.select(photo)
        save(next, page: 0)
    }

    private func removePhoto() {
        var next = avatars
        next.remove(at: page)
        save(next, page: max(0, min(page, next.photos.count - 1)))
    }

    private func save(_ next: CharacterAvatars, page: Int) {
        guard let model else { return }
        if next == avatars {
            self.page = page
            return
        }
        do {
            guard try avatars == CharacterAvatars(bot: model) else {
                load()
                showError = true
                return
            }
            try next.save(to: model, in: context)
            self.page = page
            avatars = next
            if next.photos.isEmpty {
                showingViewer = false
                motion.move(to: false)
            }
        } catch {
            showError = true
        }
    }

    private var viewer: some View {
        NavigationStack {
            AvatarPages(photos: avatars.photos, page: $page)
                .background(Color.black.ignoresSafeArea())
                .navigationTitle("\(page + 1) of \(avatars.photos.count)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close", systemImage: "xmark") { showingViewer = false }
                            .accessibilityIdentifier("character.avatar.close")
                    }
                    if model != nil {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Delete Photo", systemImage: "trash", role: .destructive) {
                                confirmingDelete = true
                            }
                            .accessibilityIdentifier("character.avatar.delete")
                        }
                    }
                }
                .overlay(alignment: .bottom) {
                    if model != nil, page > 0 {
                        Button {
                            if avatars.photos.indices.contains(page) { makeCurrent(avatars.photos[page]) }
                        } label: {
                            Label("Make Current", systemImage: "person.crop.circle.badge.checkmark")
                                .font(.headline)
                                .padding(.horizontal, 8)
                        }
                        .buttonStyle(.glass)
                        .padding(.bottom, 50)
                        .accessibilityIdentifier("character.avatar.restore")
                    }
                }
                .alert("Delete Profile Photo?", isPresented: $confirmingDelete) {
                    Button("Delete", role: .destructive) { removePhoto() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    if page == 0 && avatars.photos.count > 1 {
                        Text("The previous photo will become the current profile photo.")
                    } else {
                        Text("This photo will be removed from this character’s profile.")
                    }
                }
        }
        .preferredColorScheme(.dark)
    }
}

private struct AvatarPageIndicator: View {
    let count: Int
    let page: Int
    let motion: CharacterAvatarScroll
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 5) {
            if count > 8 {
                Text("\(page + 1) / \(count)")
                    .font(.footnote.weight(.medium).monospacedDigit())
            } else {
                ForEach(0..<count, id: \.self) { index in
                    Capsule()
                        .opacity(index == page ? 1 : 0.45)
                        .frame(width: index == page ? 15 : 6, height: 6)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(.regularMaterial, in: Capsule())
        .environment(\.colorScheme, .dark)
        .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: page)
        .opacity(motion.revealed ? 1 : 0)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: motion.revealed)
        .accessibilityHidden(true)
    }
}

private struct AvatarPicture: View {
    let data: Data

    var body: some View {
        if let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
        } else {
            ContentUnavailableView("Photo Unavailable", systemImage: "photo")
        }
    }
}

private struct AvatarPages: View {
    let photos: [Data]
    @Binding var page: Int

    var body: some View {
        TabView(selection: $page) {
            ForEach(photos.indices, id: \.self) { index in
                AvatarPicture(data: photos[index]).tag(index)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: photos.count > 1 ? .always : .never))
    }
}
