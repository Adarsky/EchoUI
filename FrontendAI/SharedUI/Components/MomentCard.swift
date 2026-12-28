import SwiftUI
import SwiftData

struct MomentCard: View {
    let moment: ChatMoment
    let open: (StoryDestination) -> Void
    let customize: (ChatMoment) -> Void
    var position: String?
    @Environment(\.modelContext) private var context
    @Environment(PrivateChatAccess.self) private var access: PrivateChatAccess?
    @Query private var folders: [ChatFolder]
    @State private var failed = false

    private var allowed: Bool {
        PrivateChatVisibility.canAccess(botID: moment.history.botID, folders: folders, isUnlocked: access?.isUnlocked == true)
    }

    var body: some View {
        if allowed {
            Button {
                open(moment.destination)
            } label: {
                MomentFace(moment: moment, design: moment.design, position: position)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("moment.open.\(moment.id)")
            .accessibilityHint("Opens this message in its original conversation")
            .overlay(alignment: .topTrailing) {
                Menu {
                    Button("Customize Card", systemImage: "paintpalette") { customize(moment) }
                    Button("Remove Bookmark", systemImage: "bookmark.slash", role: .destructive) {
                        do {
                            guard allowed else { return }
                            try moment.setBookmark(false, context: context)
                        } catch { failed = true }
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.body.bold()).foregroundStyle(.white)
                        .frame(width: 44, height: 44).contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .padding(.trailing, 4)
                .accessibilityLabel("Moment options")
                .accessibilityIdentifier("moment.options.\(moment.id)")
            }
            .alert("Couldn’t Update Bookmark", isPresented: $failed) { Button("OK", role: .cancel) {} }
        }
    }
}

struct MomentFace: View {
    let moment: ChatMoment
    let design: MomentDesign
    var position: String?

    var body: some View {
        let bot = moment.history.bot
        let illustrated = design.palette == .harbor && design.photo == nil &&
            !(design.useStoryCover && moment.history.storyCover != nil)
        let date = moment.message.timestamp ?? moment.history.date
        let quote = ChatMarkdownPreview.render(moment.quote, fallback: "Saved message")
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 6) {
                Image(systemName: "bookmark.fill").imageScale(.small)
                Text("Saved moment")
                if let position {
                    Text("·  \(position)").monospacedDigit().foregroundStyle(.white.opacity(0.82))
                }
            }
            .font(.subheadline.weight(.semibold))
            .padding(.trailing, 32)
            Text(quote)
                .multilineTextAlignment(.leading)
                .font(design.quoteFont)
                .lineLimit(3, reservesSpace: position != nil)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 50, alignment: .leading)
                .padding(.trailing, illustrated ? 86 : 8)
            HStack(spacing: 7) {
                bot.avatarImage.resizable().scaledToFill()
                    .frame(width: 26, height: 26).clipShape(Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.3)))
                    .accessibilityHidden(true)
                Text(moment.message.isUser ? "You · \(bot.name)" : bot.name)
                    .fontWeight(.semibold).lineLimit(1)
                Text(date, format: .dateTime.month(.abbreviated).day())
                    .foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "arrow.right")
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 30, height: 30)
                    .background(.white.opacity(0.18), in: Circle())
                    .overlay(Circle().strokeBorder(.white.opacity(0.2)))
            }
            .font(.footnote)
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.38), radius: 3, y: 1)
        .padding(.horizontal, 17)
        .padding(.vertical, 15)
        .frame(maxWidth: .infinity, minHeight: 158)
        .background { MomentBackdrop(design: design, cover: moment.history.storyCover) }
        .clipShape(.rect(cornerRadius: 22))
        .contentShape(.rect(cornerRadius: 22))
    }
}

struct HomeMoments: View {
    let moments: [ChatMoment]
    let open: (StoryDestination) -> Void
    let customize: (ChatMoment) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(alignment: .top, spacing: 10) {
                ForEach(Array(moments.enumerated()), id: \.element.id) { index, item in
                    MomentCard(moment: item, open: open, customize: customize,
                               position: moments.count > 1 ? "\(index + 1) / \(moments.count)" : nil)
                        .containerRelativeFrame(.horizontal)
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned(limitBehavior: .alwaysByOne))
        .scrollIndicators(.hidden)
        .contentMargins(.horizontal, 16, for: .scrollContent)
        .listRowInsets(EdgeInsets(top: 5, leading: 0, bottom: 10, trailing: 0))
        .listRowSeparator(.hidden)
        .accessibilityIdentifier("home.moments")
    }
}
