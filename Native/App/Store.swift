import AVFoundation
import SwiftUI

@Observable @MainActor
final class Store {
    private(set) var client: XClient?
    let reader: TimelineReader?
    var readerTitle = "Home"
    var readerBookmarks = Set<String>()
    var readerLikes = Set<String>()
    var sample: Bool { client == nil && reader == nil }
    private(set) var accountScreen: AccountScreen
    private(set) var browser: TwitterBrowser?
    private let screenDefaults: UserDefaults?
    var library: Library
    let prefs: Preferences
    var draft: Draft?
    var pending: Draft?
    var sending = false
    var deadline = Date()
    var error: String?
    var failures = [Feed: String]()
    var busy = Set<Feed>()
    var loaded = Set<Feed>()
    var more = [Feed: String]()
    var matches = [Feed: [String]]()
    var changing = Set<String>()
    var settings = false
    var chatLoading = false
    var accountVersion = UUID()
    var queriedChats = false
    private var sound: AVAudioPlayer?
    private var delivery: Task<Void, Never>?
    private let file: URL?

    init(prefs: Preferences = Preferences(), isolated: Bool = false, reader: TimelineReader? = nil) {
        self.prefs = prefs
        self.reader = reader
        if reader != nil {
            file = nil
            screenDefaults = nil
            accountScreen = .twitter
            library = Library(me: Person(id: "web-account", name: "Twitter", username: ""))
            return
        }
        file = isolated ? nil : URL.applicationSupportDirectory.appending(path: "Sample.json")
        let saved = isolated ? nil : Session.load()
        client = saved.map { XClient(session: $0) }
        screenDefaults = isolated ? nil : .standard
        accountScreen = isolated ? .sample : AccountScreen.restored(from: .standard)
        if let saved { library = Library(me: saved.user) } else { library = Self.readSample(file) }
        if saved == nil && accountScreen == .twitter {
            browser = TwitterBrowser(resume: true, isolated: false)
        }
    }

    func show(_ screen: AccountScreen) {
        guard sample else { return }
        guard pending == nil else {
            error = "Finish or undo your draft before switching accounts."
            return
        }
        settings = false
        if screen == .twitter {
            browser = TwitterBrowser(resume: false, isolated: screenDefaults == nil)
        } else {
            browser?.view.stopLoading()
            browser = nil
        }
        accountScreen = screen
        screenDefaults?.set(screen.rawValue, forKey: "accountScreen")
    }

    private static func readSample(_ file: URL?) -> Library {
        guard let file, let data = try? Data(contentsOf: file),
            let state = try? JSONDecoder().decode(Library.self, from: data)
        else { return .sample() }
        return state
    }

    func persist() {
        guard sample, let file else { return }
        do {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(library).write(to: file, options: [.atomic, .completeFileProtection])
        } catch { self.error = "Couldn’t save the sample account on this device." }
    }

    func switchAccount(_ next: XClient?) throws {
        if next == nil { try client?.signOut() }
        delivery?.cancel()
        pending = nil
        draft = nil
        sending = false
        client = next
        accountScreen = .sample
        screenDefaults?.set(accountScreen.rawValue, forKey: "accountScreen")
        browser = nil
        accountVersion = UUID()
        library = next.map { Library(me: $0.session.user) } ?? Self.readSample(file)
        loaded = []
        busy = []
        failures = [:]
        matches = [:]
        more = [:]
        changing = []
        chatLoading = false
        queriedChats = false
        settings = false
    }

    func visible(_ feed: Feed) -> [Post] {
        let ids: [String]
        switch feed {
        case .home: ids = library.home
        case .saved: ids = library.saved
        case .likes: ids = library.liked
        default:
            if sample {
                ids = library.posts.values.filter {
                    switch feed {
                    case .mentions: $0.text.localizedCaseInsensitiveContains(library.me.handle)
                    case .search(let q):
                        ($0.text + " " + $0.author.name + " " + $0.author.handle).localizedCaseInsensitiveContains(
                            q)
                    case .profile(let id): $0.author.id == id
                    case .replies(let id): $0.replyTo == id
                    default: false
                    }
                }.sorted { $0.date > $1.date }.map(\.id)
            } else {
                ids = matches[feed] ?? []
            }
        }

        var posts = ids.compactMap { library.posts[$0] }
        if case .replies(let parent) = feed {
            posts = posts.filter { $0.replyTo == parent }
            switch prefs.number("default_reply_sort") {
            case 1:
                posts.sort {
                    ($0.metrics.replyCount ?? 0) + ($0.metrics.likeCount ?? 0) > ($1.metrics.replyCount ?? 0)
                        + ($1.metrics.likeCount ?? 0)
                }
            case 2: posts.sort { $0.date > $1.date }
            case 3: posts.sort { ($0.metrics.likeCount ?? 0) > ($1.metrics.likeCount ?? 0) }
            default: break
            }
        }
        guard feed == .home else { return posts }
        return posts.filter {
            !library.muted.contains($0.author.id) && (!prefs.enabled("hide_retweets") || $0.repostedBy == nil)
                && (!prefs.enabled("hide_quote_tweets") || $0.quote == nil)
                && (!prefs.enabled("hide_verified_tweets") || $0.author.verified != true)
        }
    }

    func load(_ feed: Feed, refresh: Bool = false, append: Bool = false) async {
        if let reader {
            guard !busy.contains(feed), refresh || append || !loaded.contains(feed) else { return }
            busy.insert(feed)
            failures[feed] = nil
            defer { busy.remove(feed) }
            do { try await reader.read(feed, in: self, append: append) } catch is CancellationError {} catch {
                failures[feed] = ReaderIssue.unavailable.localizedDescription
            }
            return
        }
        guard let client, !busy.contains(feed), refresh || append || !loaded.contains(feed) else { return }
        let version = accountVersion
        busy.insert(feed)
        failures[feed] = nil
        defer { if accountVersion == version { busy.remove(feed) } }
        do {
            var conversation: String?
            if case .replies(let id) = feed { conversation = library.posts[id]?.conversation }
            let page = try await client.page(feed, token: append ? more[feed] : nil, conversation: conversation)
            guard version == accountVersion else { return }
            for user in page.includes?.users ?? [] {
                guard let status = user.connectionStatus, !changing.contains(user.id) else { continue }
                if status.contains("following") {
                    library.following.insert(user.id)
                } else {
                    library.following.remove(user.id)
                }
            }
            for record in page.includes?.tweets ?? [] {
                let post = page.post(record)
                if library.posts[post.id] == nil { library.posts[post.id] = post }
            }
            var ids = [String]()
            for record in page.data ?? [] {
                let post = page.post(record)
                library.posts[post.id] = post
                ids.append(post.id)
            }
            func merge(_ old: [String]) -> [String] {
                var seen = Set<String>()
                return ((append ? old : []) + ids).filter { seen.insert($0).inserted }
            }
            switch feed {
            case .home: library.home = merge(library.home)
            case .saved: library.saved = merge(library.saved)
            case .likes: library.liked = merge(library.liked)
            default: matches[feed] = merge(matches[feed] ?? [])
            }
            more[feed] = page.meta?.nextToken
            loaded.insert(feed)
        } catch {
            if version == accountVersion && !Task.isCancelled { failures[feed] = error.localizedDescription }
        }
    }

    func refresh(_ feed: Feed) async {
        func play(_ name: String) {
            guard prefs.enabled("restore_refresh_sounds"),
                let url = Bundle.main.url(forResource: name, withExtension: "aac")
            else { return }
            sound = try? AVAudioPlayer(contentsOf: url)
            sound?.play()
        }
        play("psst2")
        if sample { try? await Task.sleep(for: .milliseconds(360)) }
        await load(feed, refresh: true)
        play("pop")
    }

    func react(_ action: Reaction, _ id: String) async {
        if let reader {
            guard let post = library.posts[id] else { return }
            guard action == .bookmark else {
                reader.open(post.link(host: "x.com"))
                return
            }
            let key = action.rawValue + id
            guard changing.insert(key).inserted else { return }
            defer { changing.remove(key) }
            let save = !readerBookmarks.contains(id)
            do {
                try await reader.setBookmark(post, save: save, store: self)
                library.saved.removeAll { $0 == id }
                if save {
                    readerBookmarks.insert(id)
                    library.saved.insert(id, at: 0)
                } else {
                    readerBookmarks.remove(id)
                }
            } catch {
                self.error = "X didn’t confirm the bookmark change. Refresh Bookmarks to check its status."
            }
            return
        }
        let key = action.rawValue + id
        guard changing.insert(key).inserted else { return }
        defer { changing.remove(key) }
        let remove = library.has(action, id)
        do {
            try await client?.react(action, id: id, remove: remove)
            library.toggle(action, id)
            persist()
        } catch { report(error) }
    }

    func follow(_ person: Person) async {
        if let reader {
            if let url = TimelineReader.address(.profile(person.id), library: library) { reader.open(url) }
            return
        }
        guard changing.insert(person.id).inserted else { return }
        defer { changing.remove(person.id) }
        let remove = library.following.contains(person.id)
        do {
            try await client?.follow(person.id, remove: remove)
            if remove { library.following.remove(person.id) } else { library.following.insert(person.id) }
            persist()
        } catch { report(error) }
    }

    func delete(_ post: Post) async {
        guard reader == nil, post.author.id == library.me.id else { return }
        do {
            try await client?.delete(post.id)
            library.posts[post.id] = nil
            library.home.removeAll { $0 == post.id }
            library.saved.removeAll { $0 == post.id }
            library.liked.removeAll { $0 == post.id }
            if let parent = post.replyTo {
                let count = library.posts[parent]?.metrics.replyCount ?? 0
                library.posts[parent]?.metrics.replyCount = max(0, count - 1)
            }
            persist()
        } catch { report(error) }
    }

    func compose(_ new: Draft = Draft()) {
        if let reader {
            if let id = new.reply ?? new.quote, let post = library.posts[id] {
                reader.open(post.link(host: "x.com"))
            } else {
                reader.open(TwitterSite.Shortcut.compose.destination)
            }
            return
        }
        guard pending == nil else {
            error = "Finish or undo the current \(prefs.term("post")) first."
            return
        }
        draft = new
    }

    func enqueue(_ new: Draft) {
        guard reader == nil, pending == nil, new.canSend else { return }
        draft = nil
        pending = new
        let seconds = prefs.number("undo_tweet_timeout")
        deadline = .now.addingTimeInterval(Double(seconds))
        delivery = Task {
            if seconds > 0 { try? await Task.sleep(for: .seconds(seconds)) }
            guard !Task.isCancelled, pending?.id == new.id else { return }
            await publish()
        }
    }

    func undo() {
        guard !sending else { return }
        delivery?.cancel()
        draft = pending
        pending = nil
    }

    func publish() async {
        guard reader == nil, let draft = pending, !sending else { return }
        sending = true
        let version = accountVersion
        defer {
            if version == accountVersion {
                pending = nil
                sending = false
            }
        }
        do {
            let id = try await client?.publish(draft) ?? UUID().uuidString
            guard version == accountVersion else { return }
            let post = Post(
                id: id, author: library.me, text: draft.content,
                attachments: draft.photos.map { Attachment(jpeg: $0) },
                replyTo: draft.reply, quote: draft.quote)
            library.insert(post)
            if let parent = draft.reply { matches[.replies(parent), default: []].insert(id, at: 0) }
            matches[.profile(library.me.id), default: []].insert(id, at: 0)
            persist()
        } catch {
            if version == accountVersion {
                self.draft = draft
                report(error)
            }
        }
    }

    func loadChats(refresh: Bool = false) async {
        guard let client, !chatLoading, refresh || !queriedChats else { return }
        chatLoading = true
        defer { chatLoading = false }
        do {
            library.chats = try await client.chats()
            queriedChats = true
        } catch { report(error) }
    }

    func conversation(with person: Person) -> Chat {
        library.chats.first { $0.peers.count == 1 && $0.peers.first?.id == person.id }
            ?? Chat(id: "new:" + person.id, peers: [person], messages: [])
    }

    func send(_ text: String, to chat: Chat) async -> String? {
        guard reader == nil else { return nil }
        do {
            let id = try await client?.send(text, chat: chat) ?? chat.id
            var result = library.chats.first { $0.id == id } ?? chat
            result.id = id
            result.messages.append(Message(sender: library.me.id, text: text))
            library.chats.removeAll { $0.id == id }
            library.chats.insert(result, at: 0)
            persist()
            return id
        } catch {
            report(error)
            return nil
        }
    }

    func report(_ error: Error) {
        guard !(error is CancellationError) else { return }
        self.error = error.localizedDescription
    }
}
