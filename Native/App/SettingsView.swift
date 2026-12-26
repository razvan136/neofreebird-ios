import AuthenticationServices
import LocalAuthentication
import SwiftUI

private struct SettingLink<Destination: View>: View {
    let title: String
    let icon: String
    let color: Color
    @ViewBuilder let destination: () -> Destination

    var body: some View {
        NavigationLink {
            Form { destination() }.navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        } label: {
            Label {
                Text(title)
            } icon: {
                LensIcon(symbol: icon, color: color, size: 31)
            }
        }
    }
}

struct SettingsView: View {
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs
    @Environment(\.dismiss) private var dismiss
    @State private var lockedBusy = false
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        AccountSettings()
                    } label: {
                        HStack(spacing: 12) {
                            Avatar(person: store.library.me, size: 54)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(store.sample ? "Sample Account" : store.library.me.name).font(.headline)
                                Text(
                                    store.sample
                                        ? "Sign In to Twitter"
                                        : (store.reader == nil ? store.library.me.handle : "Native Reader")
                                )
                                .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }.padding(.vertical, 4)
                    }
                }
                Section {
                    SettingLink(title: "Appearance", icon: "paintbrush.fill", color: .indigo) { appearance }
                    SettingLink(title: "Timeline", icon: "list.bullet", color: .blue) { timeline }
                    SettingLink(
                        title: prefs.term("Posts and Replies"), icon: "bubble.left.and.bubble.right.fill",
                        color: .teal
                    ) { posts }
                    SettingLink(title: "Photos and Videos", icon: "photo.fill", color: .pink) {
                        Section {
                            flags(["hide_media_previews", "force_tweet_full_frame", "disable_double_tap_like"])
                        }
                        Section {
                            flag("download_videos")
                            if prefs.enabled("download_videos") { flag("direct_save") }
                        } footer: {
                            Text("Open a photo or video to share it or save it to Photos.")
                        }
                    }
                    SettingLink(title: "Profiles", icon: "person.fill", color: .green) {
                        flags([
                            "follow_confirm", "copy_profile_info", "show_account_location", "hide_blue_verified",
                        ])
                        Toggle("Hide Message Button", isOn: prefs.toggle("hide_message_button"))
                    }
                }
                Section {
                    SettingLink(title: "Privacy and Links", icon: "hand.raised.fill", color: .blue) { privacy }
                    SettingLink(title: "Import and Export", icon: "arrow.up.arrow.down", color: .gray) {
                        TransferSettings()
                    }
                }
                Section {
                    Link(destination: URL(string: "https://github.com/razvan136/neofreebird-ios")!) {
                        Label("Source Code", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    Link(destination: URL(string: "https://github.com/NeoFreeBird/app")!) {
                        Label("Original Project", systemImage: "bird")
                    }
                } footer: {
                    Text("NeoFreeBird for iOS · \(version)\nIndependent fork of NeoFreeBird. GPLv3.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(alignment: .top) { SkyHeader() }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
        }
        .reportErrors()
    }

    private func flag(_ key: String) -> some View {
        let title = key.uppercased() + "_TITLE"
        let english = Bundle.main.path(forResource: "en", ofType: "lproj").flatMap(Bundle.init(path:))
        let fallback = english?.localizedString(forKey: title, value: nil, table: nil) ?? key
        let name = Bundle.main.localizedString(forKey: title, value: fallback, table: nil)
        return Toggle(name, isOn: prefs.toggle(key))
    }
    private func flags(_ keys: [String]) -> some View {
        ForEach(keys, id: \.self) { key in flag(key) }
    }

    @ViewBuilder private var appearance: some View {
        Section {
            Picker("Appearance", selection: prefs.choice("native_appearance")) {
                Text("System").tag(0)
                Text("Light").tag(1)
                Text("Dark").tag(2)
            }.pickerStyle(.segmented)
            Picker("Accent Color", selection: prefs.choice(Preferences.accentKey)) {
                ForEach(Preferences.accents.indices, id: \.self) { i in
                    let swatch = Preferences.accents[i]
                    Label {
                        Text(swatch.0)
                    } icon: {
                        Image(systemName: "circle.fill").tint(swatch.1)
                    }.tag(i + 1)
                }
            }
            Picker("Text Style", selection: prefs.choice("native_text")) {
                Text("System").tag(0)
                Text("Rounded").tag(1)
                Text("Serif").tag(2)
            }
        }
        Section {
            NavigationLink("Tab Order") {
                let id = store.library.me.id
                List {
                    Section {
                        ForEach(prefs.layout(for: id), id: \.self) { tab in
                            Label(tab.rawValue, systemImage: tab.icon)
                        }.onMove { prefs.move($0, to: $1, account: id) }
                    } footer: {
                        Text("Home stays first and Search stays last. This order applies to the current account.")
                    }
                    Button("Restore Default Order") { prefs.resetTabs(for: id) }
                }.environment(\.editMode, .constant(.active)).navigationTitle("Tab Order")
            }
            flags(["square_avatars", "show_unrounded_counts", "restore_twitter_names", "disable_rtl"])
        }
    }

    @ViewBuilder private var timeline: some View {
        Section("Filters") { flags(["hide_retweets", "hide_quote_tweets", "hide_verified_tweets"]) }
        Section {
            flags([
                "hide_tweet_button", "no_tab_bar_hiding", "wide_timeline_margins", "show_scroll_indicator",
                "restore_refresh_sounds",
            ])
        }
        if !store.library.muted.isEmpty {
            Section("Muted on Home") {
                ForEach(store.library.muted.sorted(), id: \.self) { id in
                    let person = store.library.posts.values.first { $0.author.id == id }?.author
                    Button("Unmute \(person?.handle ?? id)") {
                        store.library.muted.remove(id)
                        store.persist()
                    }
                }
            }
        }
    }

    @ViewBuilder private var posts: some View {
        Section {
            Picker(prefs.term("Undo Post"), selection: prefs.choice("undo_tweet_timeout")) {
                ForEach(Preferences.timeouts, id: \.self) { seconds in
                    Text(seconds == 0 ? "Off" : "\(seconds) seconds").tag(seconds)
                }
            }
            flags(["tweet_confirm", "like_confirm", "tweet_to_image"])
        } footer: {
            Text(
                "Undo holds your \(prefs.term("post")) on this device before sending. Keep the app open until it sends."
            )
        }
        Section {
            Picker("Sort Replies", selection: prefs.choice("default_reply_sort")) {
                ForEach(Preferences.sorts.indices, id: \.self) { Text(Preferences.sorts[$0]).tag($0) }
            }
            flags([
                "restore_reply_context", "hide_bookmark_button", "hide_view_count", "show_poll_results",
                "show_quote_numbers",
            ])
            if prefs.enabled("show_quote_numbers") { flag("show_unrounded_quote_numbers") }
        }
    }

    @ViewBuilder private var privacy: some View {
        Section {
            Toggle(
                "Lock NeoFreeBird",
                isOn: Binding(
                    get: { prefs.enabled("padlock") },
                    set: { lock in
                        lockedBusy = true
                        Task {
                            defer { lockedBusy = false }
                            do {
                                if try await LAContext().evaluatePolicy(
                                    .deviceOwnerAuthentication, localizedReason: "Change NeoFreeBird lock settings"
                                ) {
                                    prefs.set("padlock", lock)
                                }
                            } catch { store.report(error) }
                        }
                    })
            ).disabled(lockedBusy)
            flag("no_history")
        }
        Section { flags(["always_open_safari", "block_link_tracking", "strip_tracking_params"]) }
        Section {
            DomainField()
        } footer: {
            Text("Shared links use this domain. Only enter a site you trust.")
        }
    }
}

private struct DomainField: View {
    @Environment(Preferences.self) private var prefs
    @State private var domain = ""
    var body: some View {
        TextField("Sharing domain", text: $domain)
            .keyboardType(.URL).autocorrectionDisabled().textInputAutocapitalization(.never)
            .onAppear { domain = prefs.domain }
            .onChange(of: domain) { _, new in
                if Preferences.valid(new) { prefs.set("sharing_domain", new.lowercased()) }
            }
        if !Preferences.valid(domain) { Text("Enter a domain like x.com.").foregroundStyle(.red) }
    }
}

private struct TransferSettings: View {
    @Environment(Preferences.self) private var prefs
    @Environment(Store.self) private var store
    @State private var document: SettingsFile?
    @State private var exporting = false
    @State private var importing = false
    @State private var reset = false
    @State private var pending: Data?
    @State private var status = ""

    var body: some View {
        Section {
            Button("Export Settings", systemImage: "square.and.arrow.up") {
                do {
                    document = try SettingsFile(prefs.export())
                    exporting = true
                } catch { store.report(error) }
            }
            Button("Import Settings", systemImage: "square.and.arrow.down") { importing = true }
            Button("Reset Settings", role: .destructive) { reset = true }
        } footer: {
            Text(
                "Compatible with NeoFreeBird preset files. Only supported preferences are applied. Account data and app lock stay on this device."
            )
        }
        .fileExporter(
            isPresented: $exporting, document: document, contentType: .json,
            defaultFilename: "NeoFreeBird-Settings"
        ) {
            if case .failure(let error) = $0 { store.report(error) }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                guard (try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) <= 512_000 else {
                    throw ClientError("This settings file is too large.")
                }
                pending = try Data(contentsOf: url)
            } catch { store.report(error) }
        }
        .confirmationDialog(
            "Replace matching settings?",
            isPresented: .init(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            titleVisibility: .visible
        ) {
            Button("Import") {
                if let pending {
                    do { status = "Imported \(try prefs.apply(pending)) settings." } catch { store.report(error) }
                }
            }
        }
        .confirmationDialog("Restore default settings?", isPresented: $reset, titleVisibility: .visible) {
            Button("Reset", role: .destructive) {
                prefs.reset()
                prefs.resetTabs(for: store.library.me.id)
                status = "Settings reset."
            }
        }
        if !status.isEmpty { Text(status).foregroundStyle(.secondary) }
    }
}

private struct AccountSettings: View {
    @Environment(Store.self) private var store
    @AppStorage("xClientID") private var clientID = ""
    @State private var busy = false
    @State private var signOut = false
    var body: some View {
        Form {
            if let reader = store.reader {
                Section {
                    Button("Open X", systemImage: "safari") {
                        store.settings = false
                        reader.open(TwitterSite.home)
                    }
                    Button("Sign Out on This Device", role: .destructive) { signOut = true }
                } header: {
                    Text("Native Reader")
                } footer: {
                    Text(
                        "Text and photo posts come from x.com. Videos are skipped. Open X to compose, react, or manage your account."
                    )
                }
            } else if store.sample {
                Section {
                    Button("Sign In to Twitter", systemImage: "person.crop.circle") {
                        store.show(.twitter)
                    }
                    .disabled(busy)
                } footer: {
                    Text(
                        "Use Twitter on x.com inside NeoFreeBird. No developer account or API key is needed. The sample feed stays on this device."
                    )
                }
                Section {
                    if let id = Authorization.configuredClientID {
                        NativeSignIn(clientID: id, busy: $busy)
                    } else {
                        DisclosureGroup("Advanced · Native X API") {
                            TextField("OAuth 2.0 Client ID", text: $clientID)
                                .textInputAutocapitalization(.never).autocorrectionDisabled()
                            NativeSignIn(clientID: clientID, busy: $busy)
                            Text(
                                "Use the public client ID of a Native App in the X Developer Console. API access and usage charges depend on your X plan."
                            )
                            .font(.footnote).foregroundStyle(.secondary)
                            Text(Authorization.redirect).textSelection(.enabled).font(.callout.monospaced())
                            Button("Copy Callback URL", systemImage: "doc.on.doc") {
                                UIPasteboard.general.string = Authorization.redirect
                            }
                            Link("X Developer Console", destination: URL(string: "https://console.x.com")!)
                        }
                    }
                }
            } else {
                Section {
                    Text(store.library.me.handle)
                    Button("Sign Out", role: .destructive) { signOut = true }
                } footer: {
                    Text("Signing out removes the session from this device and returns to the sample account.")
                }
            }
        }
        .navigationTitle("Account").navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(busy)
        .confirmationDialog("Sign out of X?", isPresented: $signOut, titleVisibility: .visible) {
            Button("Sign Out", role: .destructive) {
                if let browser = store.reader?.browser {
                    store.settings = false
                    Task { await browser.signOutFromReader() }
                } else {
                    do { try store.switchAccount(nil) } catch { store.report(error) }
                }
            }
        }
    }

}

struct NativeSignIn: View {
    let clientID: String
    @Binding var busy: Bool
    @Environment(Store.self) private var store
    @Environment(\.webAuthenticationSession) private var web

    var body: some View {
        Button("Sign In to Native Timeline") { Task { await connect() } }
            .disabled(busy || clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        if busy { ProgressView() }
    }

    private func connect() async {
        busy = true
        defer { busy = false }
        let auth = Authorization(clientID: clientID.trimmingCharacters(in: .whitespacesAndNewlines))
        do {
            let callback = try await web.authenticate(using: auth.url, callbackURLScheme: "neofreebird")
            let token = try await auth.exchange(callback)
            let client = try await XClient.connect(token)
            try store.switchAccount(client)
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            return
        } catch { store.report(error) }
    }
}
