import SafariServices
import SwiftUI
import WebKit

enum AccountScreen: String {
    case welcome, sample, twitter

    static func restored(from defaults: UserDefaults) -> AccountScreen {
        AccountScreen(rawValue: defaults.string(forKey: "accountScreen") ?? "") ?? .welcome
    }
}

struct Welcome: View {
    @State private var busy = false
    @Environment(Store.self) private var store

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Spacer(minLength: 30)
                Image(uiImage: UIImage(named: "icon_rounded.png") ?? UIImage())
                    .resizable().frame(width: 96, height: 96).accessibilityHidden(true)
                Text("NeoFreeBird").font(.largeTitle.bold())
                Text("Sign in on x.com to use Twitter here. No API key required.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
                Spacer(minLength: 44)
                Button {
                    store.show(.twitter)
                } label: {
                    Text("Sign In to Twitter").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent).controlSize(.extraLarge)
                .accessibilityIdentifier("twitter-sign-in")
                if let id = Authorization.configuredClientID {
                    NativeSignIn(clientID: id, busy: $busy)
                }
                Button("Try Sample Account") { store.show(.sample) }
                    .controlSize(.large)
                Spacer(minLength: 24)
            }
            .frame(maxWidth: 400).padding(.horizontal, 28)
            .containerRelativeFrame(.vertical, alignment: .center) { length, _ in max(480, length) }
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .disabled(busy)
        .reportErrors()
    }
}

enum TwitterSite {
    static let login = URL(string: "https://x.com/login")!
    static let home = URL(string: "https://x.com/home")!

    static func allows(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
            url.port == nil || url.port == 443, let host = url.host?.lowercased()
        else { return false }
        return ["x.com", "twitter.com"].contains { host == $0 || host.hasSuffix("." + $0) }
    }
}

// The site keeps its own authenticated browser session. No credentials, cookies,
// page scripts or web tokens are passed to the native API client.
@MainActor @Observable
final class TwitterBrowser: NSObject, WKNavigationDelegate {
    private(set) var host = "x.com"
    private(set) var loading = false
    private(set) var canGoBack = false
    private(set) var failed = false
    private(set) var clearing = false
    var outsideLink: OutsideLink?
    var blocked = false
    let view: WKWebView
    private let initial: URL
    @ObservationIgnored private var historyObservation: NSKeyValueObservation?

    struct OutsideLink: Identifiable {
        let url: URL
        var id: URL { url }
    }

    init(resume: Bool, isolated: Bool) {
        let config = WKWebViewConfiguration()
        config.websiteDataStore =
            isolated
            ? .nonPersistent()
            : WKWebsiteDataStore(
                forIdentifier: UUID(uuidString: "9B479D23-24AD-4FCB-961E-BDF23AE08F37")!)
        config.allowsInlineMediaPlayback = true
        view = WKWebView(frame: .zero, configuration: config)
        initial = resume ? TwitterSite.home : TwitterSite.login
        super.init()
        view.navigationDelegate = self
        view.allowsBackForwardNavigationGestures = true
        historyObservation = view.observe(\.canGoBack) { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                self.canGoBack = self.view.canGoBack
            }
        }
    }

    func start() {
        if view.url == nil && !view.isLoading { load(initial) }
    }

    func load(_ url: URL) {
        guard TwitterSite.allows(url), !clearing else { return }
        failed = false
        view.load(URLRequest(url: url))
    }

    func reload() {
        guard !clearing else { return }
        if failed { load(initial) } else if view.url != nil { view.reload() } else { load(initial) }
    }

    func clear() async {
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
        failed = false
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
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
        if (error as? URLError)?.code != .cancelled && !clearing { failed = true }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loading = false
        failed = true
    }
}

private struct TwitterPage: UIViewRepresentable {
    let browser: TwitterBrowser
    func makeUIView(context: Context) -> WKWebView {
        browser.start()
        return browser.view
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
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

    var body: some View {
        NavigationStack {
            ZStack {
                if browser.clearing {
                    ProgressView("Signing out…")
                } else if browser.failed {
                    ContentUnavailableView {
                        Label("Couldn’t Load Twitter", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text("Check your connection and try again.")
                    } actions: {
                        Button("Try Again") { browser.reload() }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    TwitterPage(browser: browser)
                }
            }
            .navigationTitle(browser.host)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(
                        browser.canGoBack ? "Back" : "Close",
                        systemImage: browser.canGoBack ? "chevron.backward" : "xmark"
                    ) {
                        if browser.canGoBack && !browser.failed {
                            browser.view.goBack()
                        } else {
                            store.show(.welcome)
                        }
                    }.disabled(browser.clearing)
                }
                if browser.loading {
                    ToolbarItem(placement: .topBarTrailing) { ProgressView().controlSize(.small) }
                        .sharedBackgroundVisibility(.hidden)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Home", systemImage: "house") { browser.load(TwitterSite.home) }
                        Button("Sign In", systemImage: "person.crop.circle") { browser.load(TwitterSite.login) }
                        Button("Reload", systemImage: "arrow.clockwise") { browser.reload() }
                        Divider()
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
            .sheet(item: $browser.outsideLink) { link in OutsidePage(url: link.url).ignoresSafeArea() }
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
