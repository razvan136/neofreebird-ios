import SwiftUI
import WebKit

/// Each external page gets an ephemeral browser, separate from the signed-in
/// Twitter store. Always show the current host, including after redirects.
@MainActor @Observable
private final class LinkSession: NSObject, WKNavigationDelegate {
    let start: URL
    var current: URL
    var loading = true
    var failed = false
    var back = false
    @ObservationIgnored lazy var view: WKWebView = makeView()

    init(url: URL) {
        start = url
        current = url
        super.init()
    }

    private func makeView() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.mediaTypesRequiringUserActionForPlayback = .all
        let view = WKWebView(frame: .zero, configuration: config)
        view.scrollView.delaysContentTouches = false
        view.navigationDelegate = self
        return view
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async
        -> WKNavigationActionPolicy
    {
        guard let url = action.request.url else { return .cancel }
        if action.targetFrame?.isMainFrame == false {
            return ["https", "http", "about", "blob"].contains(url.scheme) ? .allow : .cancel
        }
        guard IsWebURL(url), url.user == nil, url.password == nil else { return .cancel }
        if action.targetFrame == nil {
            webView.load(action.request)
            return .cancel
        }
        return .allow
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        failed = false
        loading = true
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        current = webView.url ?? start
        back = webView.canGoBack
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false
        back = webView.canGoBack
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loading = false
        failed = BrowserFailure.classify(error as NSError, hasPage: webView.url != nil) != nil
    }

    func webView(
        _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error
    ) {
        self.webView(webView, didFail: navigation, withError: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        failed = true
        loading = false
    }
}

struct LinkBrowser: View {
    @State private var session: LinkSession
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    init(url: URL) { _session = State(initialValue: LinkSession(url: url)) }

    var body: some View {
        NavigationStack {
            ZStack {
                BrowserPage(view: session.view) {
                    if session.view.url == nil { session.view.load(URLRequest(url: session.start)) }
                }
                if session.failed {
                    ContentUnavailableView {
                        Label("Couldn’t Load Page", systemImage: "safari")
                    } actions: {
                        Button("Try Again") { session.view.load(URLRequest(url: session.current)) }
                            .buttonStyle(.glassProminent)
                    }.background(.background)
                }
            }
            .background(alignment: .top) { SkyHeader() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 6) {
                        BirdButtonArt(size: 27)
                        Text(session.current.host ?? "Web").lineLimit(1).truncationMode(.middle)
                            .font(.system(.headline, design: .rounded))
                        if session.loading { ProgressView().controlSize(.mini) }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Reload", systemImage: "arrow.clockwise") { session.view.reload() }
                        Button("Open in Browser", systemImage: "safari") { openURL(session.current) }
                        ShareLink(item: session.current)
                    } label: {
                        Label("Page Options", systemImage: "ellipsis")
                    }
                }
                if session.back {
                    ToolbarItem(placement: .bottomBar) {
                        Button("Back", systemImage: "chevron.backward") { session.view.goBack() }
                    }
                }
            }
        }
    }
}
