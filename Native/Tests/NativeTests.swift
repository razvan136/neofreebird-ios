import WebKit
import XCTest

@testable import NeoFreeBird

@MainActor
final class NativeTests: XCTestCase {
    private func fresh() -> Store {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        return Store(prefs: Preferences(defaults: defaults), isolated: true)
    }

    func testRenderedReaderFiltersVideoAndIsolatesSampleData() async throws {
        let setup = WKWebViewConfiguration()
        setup.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .init(x: 0, y: 0, width: 390, height: 820), configuration: setup)
        let page = """
            <main>
            <div role="tab" aria-selected="true">Following</div>
            <article data-testid="tweet">
              <div data-testid="User-Name"><a href="https://x.com/jane">Jane Doe</a></div>
              <a href="https://x.com/jane/status/42"><time datetime="2026-10-15T10:21:00.000Z">Today</time></a>
              <div data-testid="tweetText">Morning <span>walk</span><img alt="🌅"></div>
              <div data-testid="tweetPhoto"><img loading="lazy" src="https://pbs.twimg.com/media/example.jpg" alt="Sunrise"></div>
              <button data-testid="unlike" aria-label="1,397 Likes. Liked">1.3K</button>
            </article>
            <article><a href="https://x.com/test/status/43">Link</a><div data-testid="tweetText">Video</div><video></video></article>
            <article><a href="https://x.com/test/status/44">Link</a><div data-testid="tweetText">Player</div><div data-testid="videoPlayer"></div></article>
            <article><a href="https://x.com/test/status/45">Link</a><div data-testid="tweetText">Preview</div><img loading="lazy" src="https://pbs.twimg.com/ext_tw_video_thumb/test.jpg"></article>
            <article><a href="https://x.com/test/status/46">Link</a><div data-testid="tweetText">Text only</div></article>
            </main>
            """
        view.loadHTMLString(
            "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'\">" + page, baseURL: nil)
        for _ in 0..<60 {
            try await Task.sleep(for: .milliseconds(100))
            if !view.isLoading { break }
        }
        let snapshot = try await RenderedPage.snapshot(view)
        XCTAssertEqual(snapshot.rows.map(\.id), ["42", "46"])
        XCTAssertEqual(snapshot.videoIDs, ["43", "44", "45"])
        let row = try XCTUnwrap(snapshot.rows.first)
        XCTAssertEqual(row.value, "Morning walk🌅")
        XCTAssertEqual(row.post().author.name, "Jane Doe")
        XCTAssertEqual(row.post().metrics.likeCount, 1397)
        XCTAssertEqual(row.post().attachments.first?.alt, "Sunrise")
        XCTAssertNil(RenderedPost.image("https://other.org/media/picture.jpg"))
        XCTAssertNil(RenderedPost.image("https://pbs.twimg.com/ext_tw_video_thumb/test.jpg"))
        let browser = TwitterBrowser(resume: true, isolated: true)
        let reader = TimelineReader(browser)
        let store = Store(prefs: fresh().prefs, isolated: true, reader: reader)
        XCTAssertTrue(store.library.posts.isEmpty)
        XCTAssertFalse(store.sample)
        reader.apply(snapshot, feed: .home, to: store, append: false)
        reader.apply(snapshot, feed: .home, to: store, append: true)
        XCTAssertEqual(store.library.home, ["42", "46"])
        XCTAssertEqual(store.readerTitle, "Following")
        XCTAssertTrue(store.readerLikes.contains("42"))
        XCTAssertEqual(store.visible(.home).count, 2)
        XCTAssertNil(TimelineReader.address(.profile("../logout"), library: store.library))
        XCTAssertEqual(TimelineReader.address(.replies("42"), library: store.library)?.path, "/jane/status/42")
    }

    func testReaderRejectsUnexpectedRedirectsAndHandlesOnlyVideoBatches() throws {
        let browser = TwitterBrowser(resume: true, isolated: true)
        let reader = TimelineReader(browser)
        let store = Store(prefs: fresh().prefs, isolated: true, reader: reader)
        let search = Feed.search("a & b #c")
        let url = try XCTUnwrap(TimelineReader.address(search, library: store.library))
        XCTAssertTrue(TimelineReader.matches(url, feed: search, requested: url))
        XCTAssertFalse(TimelineReader.matches(TwitterSite.login, feed: search, requested: url))
        XCTAssertFalse(
            TimelineReader.matches(
                TwitterSite.home, feed: .saved, requested: TwitterSite.Shortcut.bookmarks.destination))
        let videos = RenderedPage(
            rows: [], videoIDs: ["1", "2"], empty: false, viewer: nil, selectedTab: nil, offset: 0, end: true)
        reader.apply(videos, feed: .home, to: store, append: false)
        XCTAssertTrue(store.visible(.home).isEmpty)
        XCTAssertNotNil(store.more[.home])
        reader.apply(videos, feed: .home, to: store, append: true)
        XCTAssertNil(store.more[.home])
        XCTAssertTrue(store.library.posts.isEmpty)
    }

    func testThreadWaitsForRepliesAndBookmarkIsIdempotent() async throws {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let page = WKWebView(frame: .init(x: 0, y: 0, width: 375, height: 820), configuration: config)
        let html = """
            <article><a href="https://x.com/test/status/41"><time>Now</time></a>
            <div data-testid="tweetText">Parent</div></article>
            <article><a href="https://x.com/test/status/42"><time>Now</time></a>
            <div data-testid="tweetText">Original</div>
            <button data-testid="bookmark" onclick="this.dataset.testid='removeBookmark'; this.textContent+='!'">Save</button>
            </article>
            """
        page.loadHTMLString(html, baseURL: nil)
        for _ in 0..<45 {
            try await Task.sleep(for: .milliseconds(100))
            if !page.isLoading { break }
        }
        let first = try await RenderedPage.snapshot(page)
        let feed = Feed.replies("42")
        XCTAssertFalse(first.rows.contains { TimelineReader.isCandidate($0.id, feed: feed) })
        let browser = TwitterBrowser(resume: false, isolated: true)
        let reader = TimelineReader(browser)
        let store = Store(prefs: fresh().prefs, isolated: true, reader: reader)
        reader.apply(first, feed: .home, to: store, append: false)
        _ = try await page.evaluateJavaScript(
            """
            document.body.insertAdjacentHTML('beforeend','<article><a href="https://x.com/other/status/43"><time>Now</time></a><div data-testid="tweetText">New reply</div></article>')
            """)
        let next = try await RenderedPage.snapshot(page)
        reader.apply(next, feed: feed, to: store, append: false)
        XCTAssertEqual(store.visible(feed).map(\.id), ["43"])
        let request = try XCTUnwrap(TimelineReader.address(.saved, library: store.library))
        XCTAssertTrue(
            TimelineReader.matches(
                URL(string: "https://x.com/i/history/bookmarks")!, feed: .saved, requested: request))
        XCTAssertFalse(
            TimelineReader.matches(URL(string: "https://x.com/i/history/likes")!, feed: .saved, requested: request)
        )
        let absent = try await RenderedPage.bookmark(page, id: "43", save: true, perform: true)
        XCTAssertEqual(absent, "unavailable")
        let sent = try await RenderedPage.bookmark(page, id: "42", save: true, perform: true)
        XCTAssertEqual(sent, "sent")
        let verified = try await RenderedPage.bookmark(page, id: "42", save: true, perform: false)
        XCTAssertEqual(verified, "confirmed")
        let again = try await RenderedPage.bookmark(page, id: "42", save: true, perform: true)
        XCTAssertEqual(again, "confirmed")
        let title = try await page.evaluateJavaScript("document.querySelector('button').textContent")
        XCTAssertEqual(title as? String, "Save!")
    }

    func testWebsitePolicy() {
        XCTAssertTrue(TwitterSite.allows(TwitterSite.login))
        XCTAssertTrue(TwitterSite.allows(TwitterSite.home))
        XCTAssertTrue(TwitterSite.allows(URL(string: "https://mobile.twitter.com/")!))
        for link in [
            "http://x.com/", "https://x.com.example.org/", "https://example.org/?x.com",
            "https://x.com@other.org/", "https://x.com:8000/", "https://notx.com", "file:///tmp/",
        ] {
            XCTAssertFalse(TwitterSite.allows(URL(string: link)!), link)
        }
    }

    func testWebNavigationDistinguishesCancellationFromFailure() {
        let interrupted = NSError(domain: "WebKitErrorDomain", code: 102)
        XCTAssertNil(BrowserFailure.classify(interrupted, hasPage: true))
        XCTAssertEqual(BrowserFailure.classify(interrupted, hasPage: false), .handoff)
        XCTAssertNil(BrowserFailure.classify(URLError(.cancelled) as NSError, hasPage: true))
        XCTAssertEqual(BrowserFailure.classify(URLError(.timedOut) as NSError, hasPage: true), .network)
        XCTAssertEqual(BrowserFailure.classify(NSError(domain: "other", code: 102), hasPage: true), .other)
        XCTAssertFalse(TwitterSite.allows(URL(string: "x-safari-https://redirect.x.com/")!))
    }

    func testBrowserConfigurationAndShortcuts() {
        let web = TwitterBrowser(resume: true, isolated: true).view
        let name = web.configuration.applicationNameForUserAgent ?? ""
        XCTAssertTrue(name.contains("NeoFreeBird/"))
        XCTAssertTrue(name.contains("Safari/"))
        XCTAssertFalse(web.allowsBackForwardNavigationGestures)
        XCTAssertFalse(web.scrollView.delaysContentTouches)
        XCTAssertFalse(web.configuration.websiteDataStore.isPersistent)
        let destinations = TwitterSite.Shortcut.allCases.map(\.destination)
        XCTAssertEqual(destinations.count, 6)
        XCTAssertEqual(Set(destinations).count, destinations.count)
        XCTAssertTrue(destinations.allSatisfy { TwitterSite.allows($0) && $0.host == "x.com" })
    }

    func testWebsiteDoesNotReplaceNativeAccountData() async {
        let store = fresh()
        let sample = store.library.me
        store.show(.twitter)
        XCTAssertEqual(store.accountScreen, .twitter)
        XCTAssertNil(store.client)
        XCTAssertNotNil(store.browser)
        await store.browser?.clear()
        store.show(.welcome)
        XCTAssertNil(store.browser)
        store.show(.sample)
        XCTAssertEqual(store.library.me, sample)
    }

    func testUpstreamDefaultsAndMatcher() {
        let prefs = fresh().prefs
        XCTAssertTrue(prefs.enabled("hide_view_count"))
        XCTAssertTrue(prefs.enabled("restore_refresh_sounds"))
        XCTAssertEqual(prefs.number("undo_tweet_timeout"), 10)
        XCTAssertEqual(prefs.term("Repost"), "Retweet")
        XCTAssertEqual(prefs.term("New Post"), "New Tweet")
        prefs.set("restore_twitter_names", false)
        XCTAssertEqual(prefs.term("Repost"), "Repost")
    }

    func testImportIsAllowlistedAndDoesNotTouchLock() throws {
        let prefs = fresh().prefs
        let input = Data(
            #"{"format":"neofreebird-settings","formatVersion":1,"settings":{"hide_retweets":true,"sharing_domain":"bad.site/path","like_confirm":"yes","undo_tweet_timeout":-10,"unknown":true,"padlock":true}}"#
                .utf8)
        XCTAssertEqual(try prefs.apply(input), 1)
        XCTAssertTrue(prefs.enabled("hide_retweets"))
        XCTAssertFalse(prefs.enabled("padlock"))
        XCTAssertFalse(prefs.enabled("like_confirm"))
        XCTAssertEqual(prefs.domain, "x.com")
        XCTAssertEqual(prefs.number("undo_tweet_timeout"), 10)
        let exported = try prefs.export()
        prefs.reset()
        XCTAssertFalse(prefs.enabled("hide_retweets"))
        try prefs.apply(exported)
        XCTAssertTrue(prefs.enabled("hide_retweets"))
        XCTAssertThrowsError(try prefs.apply(Data("{}".utf8)))
    }

    func testLinkPrivacyPreservesQueryAndFragment() throws {
        let prefs = fresh().prefs
        let link = try XCTUnwrap(URL(string: "https://t.co/pA"))
        let expanded = "https://youtu.be/file?si=share&v=a%2Bb&UTM_source=X#chapter"
        XCTAssertEqual(
            prefs.destination(link, expansions: [link.absoluteString: expanded]).absoluteString,
            "https://youtu.be/file?v=a%2Bb#chapter")
        XCTAssertEqual(
            prefs.destination(link, expansions: [link.absoluteString: "file:///private"]).absoluteString,
            link.absoluteString)
        prefs.set("block_link_tracking", false)
        XCTAssertEqual(prefs.destination(link, expansions: [link.absoluteString: expanded]), link)
    }

    func testFiltersAndThreadSorting() {
        let store = fresh()
        store.prefs.set("hide_verified_tweets", true)
        store.prefs.set("hide_quote_tweets", true)
        store.prefs.set("hide_retweets", true)
        XCTAssertEqual(store.visible(.home).map(\.id), ["2", "3", "4", "5"])
        XCTAssertEqual(store.visible(.saved).map(\.id), ["2", "7"])
        store.prefs.set("default_reply_sort", 3)
        XCTAssertEqual(store.visible(.replies("1")).map(\.id), ["8", "9"])
        XCTAssertEqual(store.visible(.mentions).map(\.id), ["11"])
    }

    func testLocalInteractions() async throws {
        let store = fresh()
        await store.react(.like, "1")
        XCTAssertEqual(store.library.posts["1"]?.metrics.likeCount, 483)
        await store.react(.like, "1")
        XCTAssertEqual(store.library.posts["1"]?.metrics.likeCount, 482)
        await store.react(.bookmark, "1")
        XCTAssertEqual(store.visible(.saved).first?.id, "1")
        let chat = try XCTUnwrap(store.library.chats.first)
        _ = await store.send("Hello", to: chat)
        XCTAssertEqual(store.library.chats.first?.messages.last?.text, "Hello")
        XCTAssertEqual(store.visible(.search("postcard")).map(\.id), ["2"])
    }

    func testCancelThenSendReply() async throws {
        let store = fresh()
        let draft = Draft(text: "Great shot!", reply: "1")
        store.enqueue(draft)
        store.undo()
        XCTAssertEqual(store.draft, draft)
        XCTAssertNil(store.pending)
        store.enqueue(draft)
        await store.publish()
        let post = try XCTUnwrap(store.visible(.replies("1")).first)
        XCTAssertEqual(post.text, draft.text)
        XCTAssertEqual(store.library.posts["1"]?.metrics.replyCount, 3)
        await store.delete(post)
        XCTAssertEqual(store.library.posts["1"]?.metrics.replyCount, 2)
        XCTAssertFalse(Draft(text: "   ").canSend)
        XCTAssertFalse(Draft(text: String(repeating: "x", count: 281)).canSend)
    }

    func testOAuthCallbackAndPKCE() throws {
        let auth = Authorization(clientID: "example")
        XCTAssertTrue(auth.url.absoluteString.contains("code_challenge_method=S256"))
        XCTAssertFalse(auth.url.absoluteString.contains(auth.verifier))
        XCTAssertThrowsError(try auth.code(from: URL(string: Authorization.redirect + "?code=a&state=wrong")!))
        XCTAssertThrowsError(
            try auth.code(from: URL(string: "neofreebird://wrong/callback?code=a&state=" + auth.state)!))
        XCTAssertEqual(
            try auth.code(from: URL(string: Authorization.redirect + "?code=a&state=" + auth.state)!), "a")
    }

    func testTabOrderIsAccountScoped() {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let prefs = Preferences(defaults: defaults)
        prefs.move(IndexSet(integer: 2), to: 0, account: "one")
        let restored = Preferences(defaults: defaults)
        XCTAssertEqual(restored.layout(for: "one"), [.messages, .mentions, .saved])
        XCTAssertEqual(restored.layout(for: "two"), [.mentions, .saved, .messages])
        restored.resetTabs(for: "one")
        XCTAssertEqual(Preferences(defaults: defaults).layout(for: "one"), MiddleTab.allCases)
    }

    func testAPIExpansions() throws {
        let fixture = #"""
            {"data":[{"id":"3","text":"RT","author_id":"9","referenced_tweets":[{"type":"retweeted","id":"1"}]}],
             "includes":{"users":[{"id":"9","name":"Alex","username":"alex"},{"id":"2","name":"Jay","username":"jay"}],
               "tweets":[{"id":"1","text":"Hi","author_id":"2","created_at":"2026-11-03T10:58:13.000Z",
                 "attachments":{"media_keys":["test"]},"public_metrics":{"like_count":5},"possibly_sensitive":true}],
               "media":[{"media_key":"test","variants":[{"url":"https://example.org/movie","content_type":"video/mp4","bit_rate":90}]}]},
             "meta":{"next_token":"more"}}
            """#
        let page = try XClient.decoder.decode(XPage.self, from: Data(fixture.utf8))
        let post = page.post(try XCTUnwrap(page.data?.first))
        XCTAssertEqual(post.id, "1")
        XCTAssertEqual(post.repostedBy, "Alex")
        XCTAssertEqual(post.author.handle, "@jay")
        XCTAssertEqual(post.metrics.likeCount, 5)
        XCTAssertEqual(post.attachments.first?.movie?.lastPathComponent, "movie")
        XCTAssertTrue(post.sensitive)
        XCTAssertEqual(page.meta?.nextToken, "more")
    }

    func testDMGrouping() throws {
        let fixture = #"""
            {"data":[{"id":"1","sender_id":"2","text":"Hi","created_at":"2026-11-03T11:02:00Z","dm_conversation_id":"7","participant_ids":["2","3"]}],
             "includes":{"users":[{"id":"2","name":"Jo","username":"jo"}]}}
            """#
        let page = try XClient.decoder.decode(DMPage.self, from: Data(fixture.utf8))
        XCTAssertEqual(page.conversations(me: "3").first?.title, "Jo")
    }
}
