import LocalAuthentication
import SwiftUI

@main
struct NeoFreeBird: App {
    @State private var store: Store
    @State private var locked: Bool
    @State private var authenticating = false
    @State private var reason: String?
    @Environment(\.scenePhase) private var phase
    @Environment(\.layoutDirection) private var direction

    init() {
        let testing = ProcessInfo.processInfo.arguments.contains("-SampleAccount")
        let defaults = testing ? UserDefaults(suiteName: UUID().uuidString)! : .standard
        let prefs = Preferences(defaults: defaults)
        let store = Store(prefs: prefs, isolated: testing)
        if testing && ProcessInfo.processInfo.arguments.contains("-ShowWelcome") { store.show(.welcome) }
        _store = State(initialValue: store)
        _locked = State(initialValue: prefs.enabled("padlock"))
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if locked {
                    ContentUnavailableView {
                        Label("NeoFreeBird Is Locked", systemImage: "lock.fill")
                    } description: {
                        if let reason { Text(reason) }
                    } actions: {
                        Button("Unlock") { Task { await unlock() } }
                            .buttonStyle(.borderedProminent).disabled(authenticating)
                    }
                    .task { await unlock() }
                } else if store.sample && store.accountScreen == .welcome {
                    Welcome()
                } else if let browser = store.browser {
                    TwitterExperience(browser: browser)
                } else {
                    MainTabs().id(store.accountVersion)
                }
            }
            .environment(store)
            .environment(store.prefs)
            .environment(\.layoutDirection, store.prefs.enabled("disable_rtl") ? .leftToRight : direction)
            .tint(store.prefs.accent)
            .preferredColorScheme(store.prefs.appearance)
            .onChange(of: store.prefs.enabled("no_history")) { _, disabled in
                if disabled {
                    store.library.history = []
                    store.persist()
                }
            }
            .onChange(of: phase) { _, phase in
                if phase == .background && store.prefs.enabled("padlock") { locked = true }
            }
        }
    }

    private func unlock() async {
        guard !authenticating else { return }
        authenticating = true
        defer { authenticating = false }
        do {
            if try await LAContext().evaluatePolicy(
                .deviceOwnerAuthentication, localizedReason: "Unlock NeoFreeBird")
            {
                locked = false
            }
        } catch { reason = error.localizedDescription }
    }
}

enum Route: Hashable {
    case post(String)
    case profile(Person)
    case chat(Chat)
    case likes
    case search(String)
}

struct MainTabs: View {
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs

    var body: some View {
        @Bindable var store = store
        TabView {
            Tab("Home", systemImage: "house") {
                AppStack { Home() }
            }
            ForEach(prefs.layout(for: store.library.me.id), id: \.self) { tab in
                Tab(tab.rawValue, systemImage: tab.icon) {
                    AppStack {
                        switch tab {
                        case .mentions: Timeline(feed: .mentions).navigationTitle("Mentions")
                        case .saved: Timeline(feed: .saved).navigationTitle("Bookmarks")
                        case .messages:
                            if let reader = store.reader {
                                ContentUnavailableView {
                                    Label("Messages", systemImage: "envelope")
                                } description: {
                                    Text("Private conversations stay on X.")
                                } actions: {
                                    Button("Open Messages") {
                                        reader.open(TwitterSite.Shortcut.messages.destination)
                                    }
                                    .buttonStyle(.glassProminent)
                                }
                            } else {
                                Inbox()
                            }
                        }
                    }
                }
            }
            Tab(role: .search) {
                AppStack { Search() }
            }
        }
        .tabViewSearchActivation(.searchTabSelection)
        .tabBarMinimizeBehavior(prefs.enabled("no_tab_bar_hiding") ? .never : .onScrollDown)
        .tabViewBottomAccessory(isEnabled: store.pending != nil) {
            if store.sending {
                ProgressView("Sending…").progressViewStyle(.circular)
            } else if store.pending != nil {
                HStack {
                    Label(store.sample ? "Saving locally" : "Sending", systemImage: "clock")
                    Text(timerInterval: Date.distantPast...store.deadline, countsDown: true)
                        .monospacedDigit().frame(maxWidth: 50)
                    Spacer()
                    Button("Undo") { store.undo() }.fontWeight(.semibold)
                }.padding(.horizontal).font(.subheadline)
            }
        }
        .sheet(isPresented: $store.settings) { SettingsView() }
        .sheet(item: $store.draft) { draft in Composer(draft: draft).reportErrors() }
        .reportErrors()
    }
}

extension View {
    func reportErrors() -> some View { modifier(ErrorAlert()) }
}

private struct ErrorAlert: ViewModifier {
    @Environment(Store.self) private var store
    func body(content: Content) -> some View {
        content.alert(
            "NeoFreeBird", isPresented: .init(get: { store.error != nil }, set: { if !$0 { store.error = nil } })
        ) {
            Button("OK", role: .cancel) { store.error = nil }
        } message: {
            Text(store.error ?? "")
        }
    }
}

@Observable @MainActor final class Navigator {
    var path = [Route]()
    func callAsFunction(_ route: Route) { path.append(route) }
}

struct AppStack<Content: View>: View {
    @State private var navigator = Navigator()
    @ViewBuilder var root: () -> Content
    var body: some View {
        @Bindable var navigator = navigator
        NavigationStack(path: $navigator.path) {
            root()
                .navigationDestination(for: Route.self) { route in
                    switch route {
                    case .post(let id): ThreadView(id: id)
                    case .profile(let person): Profile(person: person)
                    case .chat(let chat): Conversation(chat: chat)
                    case .likes: Timeline(feed: .likes).navigationTitle("Likes")
                    case .search(let term): Timeline(feed: .search(term)).navigationTitle(term)
                    }
                }
        }.environment(navigator)
    }
}

struct Home: View {
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs

    var body: some View {
        Timeline(feed: .home)
            .navigationTitle(store.reader == nil ? "Following" : store.readerTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if store.reader != nil && store.library.me.username.isEmpty {
                        Button("Account", systemImage: "person.crop.circle") { store.settings = true }
                    } else {
                        NavigationLink(value: Route.profile(store.library.me)) {
                            Avatar(person: store.library.me, size: 36)
                        }
                        .accessibilityLabel("My Profile")
                    }
                }.sharedBackgroundVisibility(.hidden)

                ToolbarItem(placement: .principal) {
                    Button {
                        store.settings = true
                    } label: {
                        BirdButtonArt(size: 37)
                            .frame(minWidth: 44, minHeight: 44).contentShape(Circle())
                    }
                    .accessibilityLabel("Settings")
                    .simultaneousGesture(LongPressGesture().onEnded { _ in store.settings = true })
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if let reader = store.reader {
                            Button("Open X", systemImage: "safari") { reader.open(TwitterSite.home) }
                        }
                        Section("Timeline") {
                            Toggle(prefs.term("Hide Reposts"), isOn: prefs.toggle("hide_retweets"))
                            Toggle(prefs.term("Hide Quote Posts"), isOn: prefs.toggle("hide_quote_tweets"))
                            Toggle("Hide Verified Accounts", isOn: prefs.toggle("hide_verified_tweets"))
                        }
                        Button("Settings", systemImage: "gearshape") { store.settings = true }
                    } label: {
                        Image(
                            systemName: filtered
                                ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease")
                    }.accessibilityLabel("Timeline Filters")
                }
                if !prefs.enabled("hide_tweet_button") {
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Compose", systemImage: "square.and.pencil") { store.compose() }
                            .buttonStyle(.glassProminent)
                    }
                }
            }
    }

    private var filtered: Bool {
        ["hide_retweets", "hide_quote_tweets", "hide_verified_tweets"].contains { prefs.enabled($0) }
    }
}

struct Timeline: View {
    let feed: Feed
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs
    @Environment(\.displayScale) private var scale
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        GeometryReader { geometry in
            let margin =
                prefs.enabled("wide_timeline_margins")
                ? BHTTimelineGutter(geometry.size, geometry.size.width, scale, true) : 0
            List {
                if feed == .home {
                    let layout =
                        type.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout())
                    layout {
                        Text(store.reader == nil ? "Following" : store.readerTitle).font(
                            .system(.largeTitle, design: .rounded, weight: .bold)
                        )
                        .tracking(-0.8).accessibilityAddTraits(.isHeader)
                        if !type.isAccessibilitySize { Spacer(minLength: 0) }
                        if let reader = store.reader {
                            Button("Open X", systemImage: "safari") { reader.open(TwitterSite.home) }
                                .buttonStyle(.glass)
                        } else {
                            Button {
                                store.settings = true
                            } label: {
                                HStack(spacing: 5) {
                                    Text(store.sample ? "Sample" : store.library.me.handle).lineLimit(1)
                                    Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                                }.font(.subheadline.weight(.medium))
                            }.buttonStyle(.glass)
                                .accessibilityLabel(store.sample ? "Sample Account" : "Account Settings")
                        }
                    }
                    .listRowBackground(Color.clear).listRowSeparator(.hidden)
                    .listRowInsets(.init(top: 12, leading: 18, bottom: 11, trailing: 18))
                }
                FeedRows(feed: feed)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(alignment: .top) { SkyHeader() }
            .background(Color(.systemGroupedBackground))
            .contentMargins(.horizontal, margin, for: .scrollContent)
            .scrollIndicators(prefs.enabled("show_scroll_indicator") ? .visible : .hidden)
            .refreshable { await store.refresh(feed) }
            .task(id: feed) {
                await store.load(feed)
                if store.reader != nil && store.visible(feed).isEmpty && store.more[feed] != nil {
                    await store.load(feed, append: true)
                }
            }
            .onScrollPhaseChange { old, next, context in
                // Request another viewport only after an actual scroll near the end.
                let geometry = context.geometry
                guard store.reader != nil, next == .idle, old == .decelerating || old == .interacting,
                    store.more[feed] != nil, store.failures[feed] == nil, geometry.contentOffset.y > 0,
                    geometry.visibleRect.maxY > geometry.contentSize.height - 300
                else { return }
                Task { await store.load(feed, append: true) }
            }
        }
    }
}

struct FeedRows: View {
    let feed: Feed
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs
    var body: some View {
        let posts = store.visible(feed)
        ForEach(posts) { post in
            PostRow(post: post, card: [.home, .saved, .mentions, .likes].contains(feed))
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    let saved =
                        store.reader == nil
                        ? store.library.saved.contains(post.id) : store.readerBookmarks.contains(post.id)
                    Button(
                        saved ? "Remove" : "Bookmark",
                        systemImage: saved ? "bookmark.slash" : "bookmark"
                    ) {
                        Task { await store.react(.bookmark, post.id) }
                    }.tint(.blue)
                }
                .swipeActions(edge: .leading) {
                    Button("Reply", systemImage: "arrowshape.turn.up.left") {
                        store.compose(Draft(reply: post.id))
                    }
                    .tint(.indigo)
                }
        }
        Group {
            if let error = store.failures[feed] {
                ContentUnavailableView {
                    Label("Couldn’t Load", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(error)
                } actions: {
                    Button("Try Again") { Task { await store.load(feed, refresh: true) } }
                    if let reader = store.reader {
                        Button("Open X") {
                            reader.open(TimelineReader.address(feed, library: store.library) ?? TwitterSite.home)
                        }
                    }
                }
            } else if store.busy.contains(feed) {
                ProgressView().frame(maxWidth: .infinity)
            } else {
                if posts.isEmpty && (store.sample || store.loaded.contains(feed)) {
                    ContentUnavailableView(
                        prefs.term(feed.empty),
                        systemImage: "tray",
                        description: feed == .home ? Text("Check your timeline filters or pull to refresh.") : nil)
                }
                if store.more[feed] != nil {
                    Button("Load More") { Task { await store.load(feed, append: true) } }
                        .frame(maxWidth: .infinity)
                }
            }
        }.listRowSeparator(.hidden).listRowBackground(Color.clear)
    }
}
