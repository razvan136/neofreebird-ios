import SafariServices
import SwiftUI
import WebKit

enum AccountScreen: String {
    case welcome, sample, twitter

    static func restored(from defaults: UserDefaults) -> AccountScreen {
        AccountScreen(rawValue: defaults.string(forKey: "accountScreen") ?? "") ?? .welcome
    }
}

enum TwitterSite {
    enum Shortcut: String, CaseIterable, Identifiable {
        case home = "Home", search = "Search", mentions = "Mentions", messages = "Messages"
        case bookmarks = "Bookmarks", compose = "Compose"

        var id: Self { self }
        var destination: URL {
            switch self {
            case .home: TwitterSite.home
            case .search: URL(string: "https://x.com/explore")!
            case .mentions: URL(string: "https://x.com/notifications/mentions")!
            case .messages: URL(string: "https://x.com/messages")!
            case .bookmarks: URL(string: "https://x.com/i/bookmarks")!
            case .compose: URL(string: "https://x.com/compose/post")!
            }
        }

        var artwork: (symbol: String, color: Color) {
            switch self {
            case .home: ("house.fill", .blue)
            case .search: ("magnifyingglass", .indigo)
            case .mentions: ("at", .pink)
            case .messages: ("envelope.fill", .teal)
            case .bookmarks: ("bookmark.fill", .orange)
            case .compose: ("square.and.pencil", .purple)
            }
        }
    }

    static let login = URL(string: "https://x.com/login")!
    static let home = URL(string: "https://x.com/home")!

    static func allows(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
            url.port == nil || url.port == 443, let host = url.host?.lowercased()
        else { return false }
        return ["x.com", "twitter.com"].contains { host == $0 || host.hasSuffix("." + $0) }
    }
}

enum BrowserFailure: Equatable {
    case network, handoff, stopped, other

    static func classify(_ error: NSError, hasPage: Bool) -> Self? {
        if error.domain == NSURLErrorDomain {
            switch error.code {
            case NSURLErrorCancelled: return nil
            case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorTimedOut:
                return .network
            default: return .other
            }
        }
        // A cancelled navigation policy interrupts the *new* request only.
        if error.domain == "WebKitErrorDomain", error.code == 102 {
            return hasPage ? nil : .handoff
        }
        return .other
    }

    var message: String {
        switch self {
        case .network: "Check your internet connection and try again."
        case .handoff:
            "X asked to open another browser. You can try Home or continue in a separate Safari session."
        case .stopped: "The webpage stopped responding. Reload to continue."
        case .other: "Try again or open X in a separate Safari session."
        }
    }
}

// The site keeps its own authenticated browser session. No credentials, cookies,
// page scripts or web tokens are passed to the native API client.
@MainActor @Observable
final class TwitterBrowser: NSObject, WKNavigationDelegate {
    var timeline: Store?
    private(set) var pageID = UUID()
    var manual = false
    var discovering = false
    private(set) var home = false
    private(set) var commits = 0
    var detectHome: Bool { home && hasPage && !manual && timeline == nil && failure == nil && !clearing }
    @ObservationIgnored private var urlObservation: NSKeyValueObservation?
    private(set) var host = "x.com"
    private(set) var loading = false
    private(set) var canGoBack = false
    private(set) var failure: BrowserFailure?
    private(set) var hasPage = false
    private var retryDestination: URL
    private(set) var clearing = false
    var outsideLink: OutsideLink?
    var blocked = false
    @ObservationIgnored lazy var view: WKWebView = makeBrowserView()
    private let isolated: Bool
    private let initial: URL
    @ObservationIgnored private var historyObservation: NSKeyValueObservation?

    struct OutsideLink: Identifiable {
        let url: URL
        var id: URL { url }
    }

    init(resume: Bool, isolated: Bool) {
        self.isolated = isolated
        initial = resume ? TwitterSite.home : TwitterSite.login
        retryDestination = initial
        super.init()
    }

    // Wait until SwiftUI mounts the browser before creating its UIKit gesture recognizers.
    private func makeBrowserView() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore =
            isolated
            ? .nonPersistent()
            : WKWebsiteDataStore(
                forIdentifier: UUID(uuidString: "9B479D23-24AD-4FCB-961E-BDF23AE08F37")!)
        // Identify our WebKit browser, including the Mobile Safari compatibility
        // token used by iOS browsers. Keep WebKit's own platform and engine fields.
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1"
        config.applicationNameForUserAgent = "NeoFreeBird/\(version) Mobile/15E148 Safari/604.1"
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = .all
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = self
        view.allowsBackForwardNavigationGestures = false
        view.scrollView.delaysContentTouches = false
        historyObservation = view.observe(\.canGoBack) { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                self.canGoBack = self.view.canGoBack
            }
        }
        urlObservation = view.observe(\.url) { [weak self] _, _ in
            Task { @MainActor in self?.routeChanged() }
        }
        return view
    }

    private func routeChanged() {
        guard let url = view.url, TwitterSite.allows(url) else {
            home = false
            return
        }
        let path = url.path
        home = path == "/home" || path == "/" || path.isEmpty
        if path.hasPrefix("/i/flow/") || path == "/login" || path == "/logout" {
            timeline?.reader?.reset()
            timeline = nil
            manual = false
        }
    }

    func openWebsite(_ url: URL) {
        manual = true
        load(url)
    }

    func returnToReader() {
        if timeline != nil {
            manual = false
        } else {
            home = false
            manual = false
            load(TwitterSite.home)
        }
    }

    func start() {
        if view.url == nil && !view.isLoading && !clearing {
            view.load(
                URLRequest(url: retryDestination, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25))
        }
    }

    func load(_ url: URL) {
        guard TwitterSite.allows(url), !clearing else { return }
        retryDestination = url
        failure = nil
        if timeline != nil {
            // Mount a clean page for full-document navigations. Keep the
            // named WebKit data store and its session across pages.
            historyObservation = nil
            urlObservation = nil
            view.navigationDelegate = nil
            view.stopLoading()
            view = makeBrowserView()
            hasPage = false
            home = false
            canGoBack = false
            pageID = UUID()
        } else {
            view.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25))
        }
    }

    func reload() {
        guard !clearing else { return }
        if failure != nil {
            load(retryDestination)
        } else if view.url != nil {
            view.reload()
        } else {
            load(initial)
        }
    }

    weak var owner: Store?

    func signOutFromReader() async {
        await clear()
        owner?.show(.welcome)
    }

    func clear() async {
        timeline?.reader?.reset()
        timeline = nil
        urlObservation = nil
        clearing = true
        view.stopLoading()
        view.navigationDelegate = nil
        historyObservation = nil
        await view.configuration.websiteDataStore.removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async
        -> WKNavigationActionPolicy
    {
        guard !clearing, let url = action.request.url else { return .cancel }
        if action.targetFrame?.isMainFrame == false {
            return ["https", "about", "blob"].contains(url.scheme) ? .allow : .cancel
        }
        if TwitterSite.allows(url) {
            if action.targetFrame == nil {
                webView.load(action.request)
                return .cancel
            }
            return .allow
        }
        if action.navigationType == .linkActivated && IsWebURL(url) {
            outsideLink = OutsideLink(url: url)
        } else if url.scheme == "https" {
            blocked = true
        }
        return .cancel
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        loading = true
        failure = nil
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        commits += 1
        hasPage = true
        routeChanged()
        host = webView.url?.host ?? "x.com"
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false
        canGoBack = webView.canGoBack
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handle(error)
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error
    ) {
        handle(error)
    }

    private func handle(_ error: Error) {
        loading = false
        guard !clearing else { return }
        if let problem = BrowserFailure.classify(error as NSError, hasPage: hasPage) {
            failure = problem
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loading = false
        hasPage = false
        failure = .stopped
    }
}

struct BrowserPage: UIViewControllerRepresentable {
    let view: WKWebView
    let start: () -> Void
    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        view.translatesAutoresizingMaskIntoConstraints = false
        controller.view.addSubview(view)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: controller.view.topAnchor),
            view.leadingAnchor.constraint(equalTo: controller.view.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: controller.view.trailingAnchor),
            view.bottomAnchor.constraint(equalTo: controller.view.bottomAnchor),
        ])
        start()
        return controller
    }
    func updateUIViewController(_ controller: UIViewController, context: Context) {}
}

private struct OutsidePage: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}

struct TwitterWeb: View {
    @Environment(Store.self) private var store
    @Bindable var browser: TwitterBrowser
    @State private var confirmClear = false
    @State private var shortcuts = false

    private var showBack: Bool { browser.canGoBack && browser.failure == nil }

    var body: some View {
        NavigationStack {
            ZStack {
                BrowserPage(view: browser.view, start: browser.start).id(browser.pageID)
                    .allowsHitTesting(!browser.clearing && browser.failure == nil)
                    .accessibilityHidden(browser.clearing || browser.failure != nil)
                if browser.clearing {
                    ProgressView("Signing out…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity).background(.background)
                } else if let problem = browser.failure {
                    ContentUnavailableView {
                        Label(
                            "Couldn’t Load Twitter",
                            systemImage: problem == .network ? "wifi.exclamationmark" : "safari")
                    } description: {
                        Text(problem.message)
                    } actions: {
                        Button("Try Again") { browser.reload() }.buttonStyle(.glassProminent)
                        Button("Open Home") { browser.load(TwitterSite.home) }
                        Button("Use Safari") {
                            browser.outsideLink = .init(url: TwitterSite.login)
                        }
                    }.background(.background)
                } else if !browser.hasPage {
                    VStack(spacing: 22) {
                        BirdButtonArt(size: 76)
                        ProgressView().accessibilityLabel("Loading Twitter")
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.background)
                    .allowsHitTesting(false)
                }
            }
            .background(alignment: .top) { SkyHeader() }
            .navigationTitle(browser.host)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if browser.timeline != nil {
                        Button("Back to Timeline", systemImage: "chevron.backward") { browser.returnToReader() }
                    } else {
                        Button(
                            showBack ? "Back" : "Close",
                            systemImage: showBack ? "chevron.backward" : "xmark"
                        ) {
                            if showBack {
                                browser.view.goBack()
                            } else {
                                store.show(.welcome)
                            }
                        }.disabled(browser.clearing)
                    }
                }
                ToolbarItem(placement: .principal) {
                    Button {
                        shortcuts = true
                    } label: {
                        HStack(spacing: 6) {
                            BirdButtonArt(size: 27)
                            Text(browser.host).font(.system(.headline, design: .rounded)).lineLimit(1)
                            if browser.loading {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "chevron.down").font(.caption.bold()).foregroundStyle(.secondary)
                            }
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(browser.clearing)
                    .accessibilityLabel("Twitter Shortcuts")
                    .accessibilityValue(browser.host)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Native Timeline", systemImage: "list.bullet") { browser.returnToReader() }
                        Button("Home", systemImage: "house") { browser.load(TwitterSite.home) }
                        Button("Sign In", systemImage: "person.crop.circle") { browser.load(TwitterSite.login) }
                        Button("Reload", systemImage: "arrow.clockwise") { browser.reload() }
                        Button("Shortcuts", systemImage: "square.grid.2x2") { shortcuts = true }
                        Divider()
                        Button("Welcome", systemImage: "bird") { store.show(.welcome) }
                        Button("Sample Account", systemImage: "person.crop.circle.badge.checkmark") {
                            store.show(.sample)
                        }
                        Button(
                            "Sign Out on This Device", systemImage: "rectangle.portrait.and.arrow.right",
                            role: .destructive
                        ) {
                            confirmClear = true
                        }
                    } label: {
                        Label("Twitter Options", systemImage: "ellipsis")
                    }
                    .disabled(browser.clearing)
                }
            }
            .confirmationDialog(
                "Sign out of Twitter in NeoFreeBird?", isPresented: $confirmClear, titleVisibility: .visible
            ) {
                Button("Sign Out", role: .destructive) {
                    Task {
                        await browser.clear()
                        store.show(.welcome)
                    }
                }
            } message: {
                Text(
                    "This clears all Twitter website data in NeoFreeBird. Other apps and browsers keep their sessions."
                )
            }
            .sheet(isPresented: $shortcuts) {
                TwitterShortcuts { shortcut in
                    shortcuts = false
                    browser.load(shortcut.destination)
                }
                .presentationDragIndicator(.visible)
                .presentationDetents([.height(320), .large])
            }
            .sheet(item: $browser.outsideLink) { link in
                if TwitterSite.allows(link.url) {
                    OutsidePage(url: link.url).ignoresSafeArea()
                } else {
                    LinkBrowser(url: link.url)
                }
            }
            .alert("Use your Twitter login", isPresented: $browser.blocked) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(
                    "This sign-in method opens another site. Try your Twitter username, email, or phone number on x.com."
                )
            }
        }
    }
}

private struct TwitterShortcuts: View {
    let open: (TwitterSite.Shortcut) -> Void
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                HStack {
                    Text("Shortcuts").font(.system(.title, design: .rounded, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Close", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly).buttonStyle(.glass).buttonBorderShape(.circle).controlSize(.large)
                }.padding(.horizontal, 8)
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible()), count: type.isAccessibilitySize ? 2 : 3),
                    spacing: 24
                ) {
                    ForEach(TwitterSite.Shortcut.allCases) { item in
                        Button {
                            open(item)
                        } label: {
                            VStack(spacing: 9) {
                                LensIcon(symbol: item.artwork.symbol, color: item.artwork.color, size: 62)
                                Text(item.rawValue).font(.system(.subheadline, design: .rounded, weight: .medium))
                                    .lineLimit(2).minimumScaleFactor(0.83)
                            }
                            .frame(maxWidth: .infinity).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }.padding(.horizontal, 16).padding(.top, 28).padding(.bottom)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(alignment: .top) {
            CloudBanner().frame(height: 185)
                .mask(LinearGradient(colors: [.black.opacity(0.44), .clear], startPoint: .top, endPoint: .bottom))
                .ignoresSafeArea()
        }
    }
}
