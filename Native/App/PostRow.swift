import SafariServices
import SwiftUI

struct Avatar: View {
    let person: Person
    var size: CGFloat = 44
    @Environment(Preferences.self) private var prefs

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
        .clipShape(RoundedRectangle(cornerRadius: prefs.enabled("square_avatars") ? size * 0.18 : size / 2))
        .accessibilityHidden(true)
    }
}

struct Byline: View {
    let person: Person
    @Environment(Preferences.self) private var prefs
    var body: some View {
        HStack(spacing: 4) {
            Text(person.name).font(.headline)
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
            .lineSpacing(1)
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
            .sheet(item: $browser) { Safari(url: $0.url).ignoresSafeArea() }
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
private struct Safari: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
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
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs
    @Environment(Navigator.self) private var navigate
    @Environment(\.dynamicTypeSize) private var type
    @State private var confirmLike = false
    @State private var confirmDelete = false
    @State private var reveal = false
    @State private var export: ImageExport?
    @ScaledMetric(relativeTo: .body) private var avatarSize: CGFloat = 44

    private var liked: Bool { store.library.liked.contains(post.id) }
    private var bookmarked: Bool { store.library.saved.contains(post.id) }
    private var reposted: Bool { store.library.reposted.contains(post.id) }
    private var url: URL { post.link(host: prefs.domain) }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let name = post.repostedBy {
                Label(name + " " + prefs.term("reposted"), systemImage: "arrow.2.squarepath")
                    .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 11) {
                if !expanded && !type.isAccessibilitySize { avatar }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .center, spacing: 6) {
                        if expanded || type.isAccessibilitySize { avatar }
                        header
                    }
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
            }
        }
        .buttonStyle(.plain)
        .listRowInsets(.init(top: 14, leading: 16, bottom: 3, trailing: 16))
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
                let layout =
                    type.isAccessibilitySize || expanded
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 1))
                    : AnyLayout(HStackLayout(spacing: 5))
                layout {
                    Byline(person: post.author).layoutPriority(1)
                    Text(post.author.handle).font(.subheadline).foregroundStyle(.secondary)
                    if type.isAccessibilitySize && !expanded { time }
                }
            }.disabled(post.author.id.isEmpty)
            Spacer(minLength: 0)
            if !expanded && !type.isAccessibilitySize { time.fixedSize() }
            Menu {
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
                if post.author.id == store.library.me.id {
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
                    .padding(.vertical, type.isAccessibilitySize ? 0 : -9)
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

    private func glyph(_ symbol: String, _ n: Int? = nil) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.body)
            if let n, n > 0, !type.isAccessibilitySize {
                Text(count(n)).font(.footnote).monospacedDigit().lineLimit(1).minimumScaleFactor(0.8)
            }
        }.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
    }

    private var actions: some View {
        HStack(spacing: 0) {
            Button {
                store.compose(Draft(reply: post.id))
            } label: {
                glyph("bubble.left", post.metrics.replyCount)
            }
            .accessibilityLabel("Reply").accessibilityValue(String(post.metrics.replyCount ?? 0))
            Spacer(minLength: 0)
            Menu {
                Button(prefs.term(reposted ? "Undo Repost" : "Repost"), systemImage: "arrow.2.squarepath") {
                    react(.repost)
                }
                Button("Quote", systemImage: "quote.bubble") { store.compose(Draft(quote: post.id)) }
            } label: {
                glyph("arrow.2.squarepath", post.metrics.retweetCount).foregroundStyle(
                    reposted ? .green : Color.secondary)
            }.accessibilityLabel(prefs.term("Repost")).accessibilityValue(String(post.metrics.retweetCount ?? 0))
            Spacer(minLength: 0)
            Button(action: like) {
                glyph(liked ? "heart.fill" : "heart", post.metrics.likeCount)
                    .foregroundStyle(liked ? .pink : Color.secondary).symbolEffect(.bounce, value: liked)
            }.accessibilityLabel(liked ? "Unlike" : "Like").accessibilityValue(String(post.metrics.likeCount ?? 0))
            if !prefs.enabled("hide_bookmark_button") {
                Spacer(minLength: 0)
                Button {
                    react(.bookmark)
                } label: {
                    glyph(bookmarked ? "bookmark.fill" : "bookmark").foregroundStyle(
                        bookmarked ? prefs.accent : Color.secondary)
                }.accessibilityLabel(bookmarked ? "Remove Bookmark" : "Bookmark")
            }
            Spacer(minLength: 0)
            if store.sample {
                ShareLink(item: post.author.handle + " · " + post.text) { glyph("square.and.arrow.up") }
            } else {
                ShareLink(item: url) { glyph("square.and.arrow.up") }
            }
        }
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
