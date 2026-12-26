import SwiftUI

struct Avatar: View {
    let person: Person
    var size: CGFloat = 44
    @Environment(Preferences.self) private var prefs

    private var outline: RoundedRectangle {
        RoundedRectangle(cornerRadius: prefs.enabled("square_avatars") ? size * 0.18 : size / 2)
    }

    var body: some View {
        Group {
            if let i = person.samplePortrait, let atlas = UIImage(named: "People.jpg") {
                Image(uiImage: atlas).resizable().frame(width: size * 2, height: size * 2)
                    .offset(x: i.isMultiple(of: 2) ? size / 2 : -size / 2, y: i < 2 ? size / 2 : -size / 2)
            } else {
                AsyncImage(url: person.profileImageUrl) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFill()
                    } else {
                        Color.secondary.opacity(0.14).overlay {
                            Text(String(person.name.prefix(1))).font(.headline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(outline)
        .overlay { outline.strokeBorder(.primary.opacity(0.09), lineWidth: 0.65) }
        .accessibilityHidden(true)
    }
}

struct Byline: View {
    let person: Person
    var font: Font = .headline
    @Environment(Preferences.self) private var prefs
    var body: some View {
        HStack(spacing: 4) {
            Text(person.name).font(font)
            if person.verified == true && !prefs.enabled("hide_blue_verified") {
                Image(systemName: "checkmark.seal.fill").font(.subheadline)
                    .foregroundStyle(.blue).accessibilityLabel("Verified")
            }
        }
    }
}

struct PostText: View {
    let post: Post
    @Environment(Preferences.self) private var prefs
    @Environment(Store.self) private var store
    @Environment(Navigator.self) private var navigate
    @State private var browser: WebPage?

    var body: some View {
        Text(attributed)
            .font(prefs.bodyFont)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .environment(
                \.openURL,
                OpenURLAction { url in
                    if url.scheme == "nfbsearch", let token = url.lastPathComponent.removingPercentEncoding {
                        if let person = store.library.posts.values.first(where: {
                            $0.author.handle.lowercased() == token.lowercased()
                        })?.author {
                            navigate(.profile(person))
                        } else {
                            navigate(.search(token))
                        }
                        return .handled
                    }
                    guard IsWebURL(url) else { return .discarded }
                    let target = prefs.destination(url, expansions: post.links)
                    if prefs.enabled("always_open_safari") { return .systemAction(target) }
                    browser = WebPage(url: target)
                    return .handled
                }
            )
            .sheet(item: $browser) { LinkBrowser(url: $0.url) }
    }

    private var attributed: AttributedString {
        var result = AttributedString(post.text)
        for match in post.text.matches(of: /https?:\/\/[^\s]+|[@#][\p{L}\p{N}_]+/) {
            guard let range = Range(match.range, in: result) else { continue }
            let value = String(match.output)
            if value.hasPrefix("http") {
                result[range].link = URL(string: value)
            } else if post.text[..<match.range.lowerBound].last?.isLetter != true {
                result[range].link = URL(string: "nfbsearch://term/")!.appending(component: value)
            }
        }
        return result
    }
}

private struct WebPage: Identifiable {
    let url: URL
    var id: URL { url }
}
struct Quote: View {
    let post: Post
    var fullText = false
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Avatar(person: post.author, size: 22)
                Byline(person: post.author)
                Text(post.author.handle).font(.subheadline).foregroundStyle(.secondary)
            }.lineLimit(1)
            Text(post.text).lineLimit(fullText ? nil : 5).font(.subheadline)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(12)
            .overlay { RoundedRectangle(cornerRadius: 16).stroke(.quaternary) }
    }
}

struct PostRow: View {
    let post: Post
    var expanded = false
    var card = false
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs
    @Environment(Navigator.self) private var navigate
    @Environment(\.dynamicTypeSize) private var type
    @State private var confirmLike = false
    @State private var confirmDelete = false
    @State private var reveal = false
    @State private var export: ImageExport?
    @ScaledMetric(relativeTo: .body) private var avatarSize: CGFloat = 44

    private var liked: Bool {
        store.reader == nil ? store.library.liked.contains(post.id) : store.readerLikes.contains(post.id)
    }
    private var bookmarked: Bool {
        store.reader == nil ? store.library.saved.contains(post.id) : store.readerBookmarks.contains(post.id)
    }
    private var reposted: Bool { store.library.reposted.contains(post.id) }
    private var url: URL { post.link(host: prefs.domain) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let name = post.repostedBy {
                Label(
                    store.reader == nil ? name + " " + prefs.term("reposted") : name,
                    systemImage: "arrow.2.squarepath"
                )
                .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                avatar
                header
            }.padding(.bottom, 4)
            if prefs.enabled("restore_reply_context"), let id = post.replyTo,
                let parent = store.library.posts[id]
            {
                Button("Replying to \(parent.author.handle)") { navigate(.post(id)) }
                    .font(.subheadline).foregroundStyle(.tint)
            }
            if !post.text.isEmpty {
                PostText(post: post).frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { open() }
                    .accessibilityAction(named: "View conversation") { open() }
            }
            extras
            if expanded {
                Text(post.date.formatted(date: .abbreviated, time: .shortened))
                    .font(.subheadline).foregroundStyle(.secondary).padding(.top, 6)
            }
            if prefs.enabled("show_quote_numbers") || !prefs.enabled("hide_view_count") {
                stats
            }
            actions
        }
        .buttonStyle(.plain)
        .listRowInsets(
            .init(top: card ? 21 : 16, leading: card ? 25 : 18, bottom: card ? 12 : 4, trailing: card ? 25 : 18)
        )
        .listRowSeparator(card ? .hidden : .automatic)
        .listRowBackground(
            Group {
                if card {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(Color(.secondarySystemGroupedBackground))
                        .overlay { RoundedRectangle(cornerRadius: 28).strokeBorder(.primary.opacity(0.055)) }
                        .shadow(color: Color.black.opacity(0.045), radius: 4, y: 2)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                }
            }
        )
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .confirmationDialog(prefs.term("Like this post?"), isPresented: $confirmLike, titleVisibility: .visible) {
            Button("Like") { react(.like) }
        }
        .confirmationDialog(
            prefs.term("Delete this post?"), isPresented: $confirmDelete, titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) { Task { await store.delete(post) } }
        }
        .sheet(item: $export) { Activity(items: [$0.image]) }
    }

    private func open() { if !expanded { navigate(.post(post.id)) } }
    private func react(_ action: Reaction) { Task { await store.react(action, post.id) } }
    private func like() {
        if !liked && prefs.enabled("like_confirm") { confirmLike = true } else { react(.like) }
    }

    private var avatar: some View {
        Button {
            navigate(.profile(post.author))
        } label: {
            Avatar(person: post.author, size: min(avatarSize, 56))
                .shadow(color: .black.opacity(0.13), radius: 2, y: 1)
        }.accessibilityLabel("View \(post.author.name)’s profile").disabled(post.author.id.isEmpty)
    }

    private var time: some View {
        TimelineView(.everyMinute) { clock in
            Text(post.date.shortTime(now: clock.date)).font(.subheadline).foregroundStyle(.secondary)
                .accessibilityLabel(post.date.formatted(date: .abbreviated, time: .shortened))
        }
    }

    private var header: some View {
        HStack(spacing: 5) {
            Button {
                navigate(.profile(post.author))
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Byline(person: post.author, font: .system(.headline, design: .rounded, weight: .bold))
                        .layoutPriority(1)
                    Text(post.author.handle).font(.subheadline).foregroundStyle(.secondary)
                    if type.isAccessibilitySize && !expanded { time }
                }
            }.disabled(post.author.id.isEmpty)
            Spacer(minLength: 0)
            if !expanded && !type.isAccessibilitySize { time.fixedSize() }
            Menu {
                if let reader = store.reader {
                    Button("Open on X", systemImage: "safari") { reader.open(post.link(host: "x.com")) }
                }
                if !expanded {
                    Button("View Conversation", systemImage: "bubble.left.and.bubble.right") { open() }
                }
                Button("Copy Text", systemImage: "doc.on.doc") { UIPasteboard.general.string = post.text }
                if !store.sample {
                    Button("Copy Link", systemImage: "link") { UIPasteboard.general.url = url }
                }
                if prefs.enabled("tweet_to_image") {
                    Button("Share as Image", systemImage: "photo") {
                        let card = Quote(post: post, fullText: true).padding().frame(width: 380).background(
                            .background
                        ).environment(prefs)
                        let renderer = ImageRenderer(content: card)
                        renderer.scale = 3
                        if let image = renderer.uiImage { export = ImageExport(image: image) }
                    }
                }
                if store.reader == nil && post.author.id == store.library.me.id {
                    Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } else if !post.author.id.isEmpty {
                    Button("Mute \(post.author.handle) on Home", systemImage: "speaker.slash") {
                        store.library.muted.insert(post.author.id)
                        store.persist()
                    }
                }
            } label: {
                Image(systemName: "ellipsis").foregroundStyle(.secondary)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
                    .padding(.trailing, -11)
            }.accessibilityLabel("More Actions")
        }.lineLimit(type.isAccessibilitySize ? 2 : 1)
    }

    @ViewBuilder private var extras: some View {
        if !post.attachments.isEmpty {
            if (post.sensitive || prefs.enabled("hide_media_previews")) && !reveal {
                Button(post.sensitive ? "Show Sensitive Media" : "Show Media", systemImage: "eye") {
                    reveal = true
                }
                .foregroundStyle(.tint).padding(.vertical, 10)
            } else {
                MediaStrip(items: post.attachments, like: like).padding(.top, 6)
            }
        }
        if let id = post.quote, let quoted = store.library.posts[id] {
            Button {
                navigate(.post(id))
            } label: {
                Quote(post: quoted)
            }.padding(.top, 6)
        }
        if let poll = post.poll {
            PollView(poll: poll)
            if !store.sample && poll.votingStatus != "closed" { Link("Vote on X", destination: url) }
        }
    }

    private var stats: some View {
        HStack {
            if prefs.enabled("show_quote_numbers"), let n = post.metrics.quoteCount {
                Text("\(count(n, exact: prefs.enabled("show_unrounded_quote_numbers"))) Quotes")
            }
            if !prefs.enabled("hide_view_count"), let n = post.metrics.impressionCount {
                Text("\(count(n)) Views")
            }
        }.font(.footnote).foregroundStyle(.secondary)
    }

    private func count(_ n: Int, exact: Bool = false) -> String {
        exact || prefs.enabled("show_unrounded_counts")
            ? n.formatted() : n.formatted(.number.notation(.compactName))
    }

    private func glyph(_ symbol: String, _ color: Color, _ n: Int? = nil, active: Bool = false) -> some View {
        HStack(spacing: 6) {
            LensIcon(symbol: symbol, color: color, size: 30)
                .overlay {
                    if active { Circle().stroke(color.opacity(0.7), lineWidth: 1.6).padding(-2.5) }
                }
            if let n, n > 0, !type.isAccessibilitySize {
                Text(count(n)).font(.system(.footnote, design: .rounded, weight: .semibold))
                    .contentTransition(.numericText()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            }
        }.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
    }

    private var actions: some View {
        HStack(spacing: 0) {
            Button {
                if store.reader != nil && !expanded { open() } else { store.compose(Draft(reply: post.id)) }
            } label: {
                glyph("bubble.left", .blue, post.metrics.replyCount)
            }
            .accessibilityLabel(store.reader == nil ? "Reply" : (expanded ? "Reply on X" : "Read Replies"))
            .accessibilityValue(
                String(post.metrics.replyCount ?? 0))
            Spacer(minLength: 0)
            Menu {
                Button(prefs.term(reposted ? "Undo Repost" : "Repost"), systemImage: "arrow.2.squarepath") {
                    react(.repost)
                }
                Button("Quote", systemImage: "quote.bubble") { store.compose(Draft(quote: post.id)) }
            } label: {
                glyph("arrow.2.squarepath", .green, post.metrics.retweetCount, active: reposted).foregroundStyle(
                    reposted ? .green : Color.secondary)
            }.accessibilityLabel(prefs.term("Repost")).accessibilityValue(String(post.metrics.retweetCount ?? 0))
            Spacer(minLength: 0)
            Button(action: like) {
                glyph(liked ? "heart.fill" : "heart", .pink, post.metrics.likeCount, active: liked)
                    .foregroundStyle(liked ? .pink : Color.secondary).symbolEffect(.bounce, value: liked)
            }.accessibilityLabel(store.reader == nil ? (liked ? "Unlike" : "Like") : "Open on X to like")
                .accessibilityValue(String(post.metrics.likeCount ?? 0))
            if !prefs.enabled("hide_bookmark_button") {
                Spacer(minLength: 0)
                Button {
                    react(.bookmark)
                } label: {
                    if store.changing.contains(Reaction.bookmark.rawValue + post.id) {
                        ProgressView().frame(width: 44, height: 44)
                    } else {
                        glyph(bookmarked ? "bookmark.fill" : "bookmark", .orange, active: bookmarked)
                            .foregroundStyle(
                                bookmarked ? prefs.accent : Color.secondary
                            )
                            .symbolEffect(.bounce, value: bookmarked)
                    }
                }.accessibilityLabel(bookmarked ? "Remove Bookmark" : "Bookmark")
            }
            Spacer(minLength: 0)
            if store.sample {
                ShareLink(item: post.author.handle + " · " + post.text) { glyph("square.and.arrow.up", .indigo) }
            } else {
                ShareLink(item: url) { glyph("square.and.arrow.up", .indigo) }
            }
        }
        .padding(.horizontal, -6)
        .sensoryFeedback(.selection, trigger: liked)
        .sensoryFeedback(.selection, trigger: bookmarked)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .foregroundStyle(.secondary).accessibilityElement(children: .contain)
    }
}

extension Date {
    func shortTime(now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(self)))
        if seconds < 60 { return "now" }
        if seconds < 3600 { return "\(seconds / 60)m" }
        if seconds < 86400 { return "\(seconds / 3600)h" }
        return formatted(.dateTime.month(.abbreviated).day())
    }
}

struct PollView: View {
    let poll: Poll
    @Environment(Preferences.self) private var prefs
    var body: some View {
        let total = poll.options.reduce(0) { $0 + $1.votes }
        let results = prefs.enabled("show_poll_results") || poll.votingStatus == "closed"
        VStack(spacing: 6) {
            ForEach(poll.options.indices, id: \.self) { index in
                let option = poll.options[index]
                let ratio = Double(option.votes) / Double(max(1, total))
                HStack {
                    Text(option.label)
                    Spacer()
                    if results { Text(ratio.formatted(.percent.precision(.fractionLength(0)))) }
                }.font(.subheadline).padding(9).background {
                    GeometryReader { geo in
                        if results { Rectangle().fill(.tint.opacity(0.2)).frame(width: geo.size.width * ratio) }
                    }.background(.quaternary).clipShape(.rect(cornerRadius: 8))
                }
            }
            Text("\(total) votes" + (poll.votingStatus == "closed" ? " · Final results" : ""))
                .font(.caption).foregroundStyle(.secondary)
        }.padding(.top, 6)
    }
}
