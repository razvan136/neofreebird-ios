import SwiftUI
import WebKit

enum ReaderIssue: LocalizedError {
    case unavailable, unsupported

    var errorDescription: String? {
        switch self {
        case .unavailable: "No readable posts appeared. Try again or open X to check the page."
        case .unsupported: "Open X to see this page."
        }
    }
}

@MainActor
final class TimelineReader {
    weak var browser: TwitterBrowser?
    private var lastFeed: Feed?
    private var offsets = [Feed: Double]()
    private var request = UUID()

    init(_ browser: TwitterBrowser) {
        self.browser = browser
    }

    static func address(_ feed: Feed, library: Library) -> URL? {
        switch feed {
        case .home: return TwitterSite.home
        case .saved: return TwitterSite.Shortcut.bookmarks.destination
        case .mentions: return TwitterSite.Shortcut.mentions.destination
        case .search(let term):
            return URL(string: "https://x.com/search")!.appending(queryItems: [
                URLQueryItem(name: "q", value: term), URLQueryItem(name: "f", value: "live"),
            ])
        case .profile(let name):
            guard name.wholeMatch(of: /[A-Za-z0-9_]{1,15}/) != nil else { return nil }
            return URL(string: "https://x.com/")!.appending(component: name)
        case .likes:
            guard !library.me.username.isEmpty else { return nil }
            return URL(string: "https://x.com/")!.appending(component: library.me.username).appending(
                component: "likes")
        case .replies(let id):
            return library.posts[id]?.link(host: "x.com")
        }
    }

    static func matches(_ actual: URL, feed: Feed, requested: URL) -> Bool {
        let path = actual.path.lowercased()
        switch feed {
        case .saved:
            return path == "/i/history" || path.hasPrefix("/i/history/bookmarks") || path == "/i/bookmarks"
                || path.hasPrefix("/i/bookmarks/") || path.hasPrefix("/bookmarks/") || path == "/bookmarks"
        case .home: return path == "/home" || path == "/" || path.isEmpty
        case .replies(let id): return path.hasSuffix("/status/" + id)
        case .search(let term):
            let query = URLComponents(url: actual, resolvingAgainstBaseURL: false)?.queryItems
            return path == "/search" && query?.first(where: { $0.name == "q" })?.value == term
        default: return path == requested.path.lowercased()
        }
    }

    // A thread page initially contains just the root, and may also show
    // older posts from the conversation above it.
    static func isCandidate(_ id: String, feed: Feed) -> Bool {
        guard case .replies(let root) = feed else { return true }
        guard let value = UInt64(id), let original = UInt64(root) else { return false }
        return value > original
    }

    func open(_ url: URL) {
        request = UUID()
        lastFeed = nil
        browser?.openWebsite(url)
    }

    func setBookmark(_ post: Post, save: Bool, store: Store) async throws {
        guard let browser, browser.timeline === store, !browser.manual, !browser.clearing else {
            throw ReaderIssue.unavailable
        }
        let ticket = UUID()
        request = ticket
        var sent = false
        var loaded = false
        for _ in 0..<42 {
            guard request == ticket, browser.timeline === store, !browser.manual, !browser.clearing else {
                throw CancellationError()
            }
            if let url = browser.view.url, TwitterSite.allows(url), browser.hasPage {
                let status = try await RenderedPage.bookmark(browser.view, id: post.id, save: save, perform: !sent)
                if status == "confirmed" { return }
                if status == "sent" { sent = true }
            }
            if !sent && !loaded {
                loaded = true
                lastFeed = nil
                browser.load(post.link(host: "x.com"))
            }
            try await Task.sleep(for: .milliseconds(260))
        }
        throw ReaderIssue.unavailable
    }

    func reset() {
        request = UUID()
        lastFeed = nil
    }

    /// A single WebKit page serves the tabs. Discard results from earlier
    /// navigations when the user changes tabs, signs out or opens the browser.
    func read(_ feed: Feed, in store: Store, append: Bool) async throws {
        guard let browser, let url = Self.address(feed, library: store.library) else {
            throw ReaderIssue.unsupported
        }
        let ticket = UUID()
        request = ticket
        func check() throws {
            try Task.checkCancellation()
            guard request == ticket, !browser.clearing, !browser.manual, browser.timeline === store else {
                throw CancellationError()
            }
        }
        let continuing = append && lastFeed == feed && browser.failure == nil
        if !continuing {
            lastFeed = nil
            let commit = browser.commits
            browser.load(url)
            for _ in 0..<60 {
                try await Task.sleep(for: .milliseconds(200))
                try check()
                if browser.failure != nil { throw ReaderIssue.unavailable }
                if browser.commits != commit { break }
            }
            guard browser.commits != commit else { throw ReaderIssue.unavailable }
        }

        guard let loadedURL = browser.view.url, TwitterSite.allows(loadedURL),
            Self.matches(loadedURL, feed: feed, requested: url)
        else { throw ReaderIssue.unsupported }
        let previous = append ? Set(store.idsForPage(feed)) : []
        let attempts = append ? 4 : 3
        var didRead = false
        for step in 0..<attempts {
            try check()
            if append && !continuing && step == 0 {
                // After a tab switch X has to lay out the list again before
                // WebKit can restore a scroll position.
                for _ in 0..<36 {
                    try check()
                    if let page = try? await RenderedPage.snapshot(browser.view), page.ready { break }
                    try await Task.sleep(for: .milliseconds(240))
                }
                try check()
            }
            if step > 0 || append {
                let scroll = browser.view.scrollView
                let height = max(1, scroll.bounds.height)
                let target =
                    (step == 0 && !continuing ? offsets[feed, default: 0] : scroll.contentOffset.y) + height * 0.88
                let maximum = max(0, scroll.contentSize.height - height)
                scroll.setContentOffset(CGPoint(x: 0, y: min(target, maximum)), animated: false)
                try await Task.sleep(for: .milliseconds(420))
            }
            var page: RenderedPage?
            let first = step == 0 && !continuing
            for attempt in 0..<(first ? 48 : 8) {
                try check()
                guard let current = browser.view.url, TwitterSite.allows(current),
                    Self.matches(current, feed: feed, requested: url)
                else { throw ReaderIssue.unsupported }
                let candidate = try? await RenderedPage.snapshot(browser.view)
                try check()
                if feed == .saved, current.path == "/i/history", let candidate, !candidate.rows.isEmpty,
                    !current.absoluteString.localizedCaseInsensitiveContains("bookmarks"),
                    candidate.selectedTab?.localizedCaseInsensitiveContains("bookmark") != true,
                    !candidate.rows.contains(where: { $0.bookmarked })
                {
                    try await Task.sleep(for: .milliseconds(250))
                    continue
                }
                if let candidate, candidate.ready {
                    page = candidate
                    let useful = candidate.rows.contains {
                        Self.isCandidate($0.id, feed: feed) && !previous.contains($0.id)
                    }
                    if useful { break }
                    if case .replies = feed {
                        if attempt >= (first ? 11 : 4) { break }
                    } else if attempt >= 3 && (candidate.empty || !candidate.end) {
                        break
                    }
                }
                try await Task.sleep(for: .milliseconds(240))
            }
            guard let page else { break }
            let newPosts = page.rows.contains { Self.isCandidate($0.id, feed: feed) && !previous.contains($0.id) }
            apply(page, feed: feed, to: store, append: append || didRead)
            didRead = true
            if newPosts || page.empty { break }
        }
        if !didRead { throw ReaderIssue.unavailable }
    }

    func apply(_ page: RenderedPage, feed: Feed, to store: Store, append: Bool) {
        lastFeed = feed
        offsets[feed] = page.offset
        var ids = append ? store.idsForPage(feed) : []
        let oldCount = ids.count
        let excluded = Set(page.videoIDs)
        for id in excluded {
            store.library.posts.removeValue(forKey: id)
            ids.removeAll { $0 == id }
        }
        for row in page.rows where !excluded.contains(row.id) {
            var post = row.post()
            if case .replies(let root) = feed {
                guard Self.isCandidate(post.id, feed: feed) else { continue }
                post.replyTo = root
            } else if let prior = store.library.posts[post.id] {
                post.replyTo = prior.replyTo
            }
            store.library.posts[post.id] = post
            if !ids.contains(post.id) { ids.append(post.id) }
            if row.liked { store.readerLikes.insert(post.id) } else { store.readerLikes.remove(post.id) }
            if row.reposted {
                store.library.reposted.insert(post.id)
            } else {
                store.library.reposted.remove(post.id)
            }
            if row.bookmarked || feed == .saved {
                store.readerBookmarks.insert(post.id)
            } else {
                store.readerBookmarks.remove(post.id)
            }
        }
        if feed == .home {
            if let viewer = page.viewer {
                store.library.me =
                    store.library.posts.values.first { $0.author.id == viewer.lowercased() }?.author
                    ?? Person(id: viewer.lowercased(), name: viewer, username: viewer)
            }
            store.readerTitle = page.selectedTab.flatMap { $0.isEmpty ? nil : $0 } ?? "Home"
        }
        store.setIDs(ids, feed: feed)
        store.loaded.insert(feed)
        // X often mounts just one screen before it adds the next batch.
        // Allow one advance even when that initial layout has no scroll range.
        store.more[feed] = page.empty || (append && page.end && ids.count <= oldCount) ? nil : "next"
    }
}

extension Store {
    func idsForPage(_ feed: Feed) -> [String] {
        switch feed {
        case .home: library.home
        case .saved: library.saved
        case .likes: library.liked
        default: matches[feed] ?? []
        }
    }

    func setIDs(_ ids: [String], feed: Feed) {
        switch feed {
        case .home: library.home = ids
        case .saved: library.saved = ids
        case .likes: library.liked = ids
        default: matches[feed] = ids
        }
    }
}

struct TwitterExperience: View {
    @Environment(Preferences.self) private var prefs
    @Environment(Store.self) private var owner
    let browser: TwitterBrowser

    var body: some View {
        ZStack {
            // Leave the same WKWebView mounted so login state, page layout and
            // the touch configuration survive the transition to SwiftUI.
            TwitterWeb(browser: browser)
                .allowsHitTesting(browser.timeline == nil || browser.manual)
                .accessibilityHidden(browser.timeline != nil && !browser.manual)
            if let timeline = browser.timeline {
                MainTabs().environment(timeline)
                    .background(Color(.systemBackground).ignoresSafeArea())
                    .opacity(browser.manual ? 0 : 1)
                    .allowsHitTesting(!browser.manual)
                    .accessibilityHidden(browser.manual)
            }
            if browser.discovering {
                VStack(spacing: 20) {
                    BirdButtonArt(size: 78)
                    ProgressView("Loading timeline…")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.background)
                .background(alignment: .top) { SkyHeader() }
            }
        }
        .onAppear { browser.owner = owner }
        .task(id: browser.detectHome) {
            guard browser.detectHome else { return }
            browser.discovering = true
            defer { browser.discovering = false }
            for _ in 0..<48 {
                guard browser.detectHome, !Task.isCancelled else { return }
                if let page = try? await RenderedPage.snapshot(browser.view), page.ready,
                    browser.detectHome, !Task.isCancelled
                {
                    try? await Task.sleep(for: .milliseconds(1200))
                    guard browser.detectHome, !Task.isCancelled else { return }
                    let page = (try? await RenderedPage.snapshot(browser.view)) ?? page
                    let reader = TimelineReader(browser)
                    let timeline = Store(prefs: prefs, isolated: true, reader: reader)
                    reader.apply(page, feed: .home, to: timeline, append: false)
                    browser.timeline = timeline
                    return
                }
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            }
        }
    }
}
