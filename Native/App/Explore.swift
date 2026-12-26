import SwiftUI

struct ThreadView: View {
    let id: String
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs

    var body: some View {
        let feed = Feed.replies(id)
        List {
            if let post = store.library.posts[id] {
                if prefs.enabled("restore_reply_context"), let parent = post.replyTo,
                    let original = store.library.posts[parent]
                {
                    PostRow(post: original)
                }
                PostRow(post: post, expanded: true)
                Section {
                    FeedRows(feed: feed)
                } header: {
                    HStack {
                        Text("Replies").font(.headline).foregroundStyle(.primary)
                        Spacer()
                        Picker("Sort Replies", selection: prefs.choice("default_reply_sort")) {
                            ForEach(Preferences.sorts.indices, id: \.self) { Text(Preferences.sorts[$0]).tag($0) }
                        }.pickerStyle(.menu)
                    }
                }
            } else {
                ContentUnavailableView(prefs.term("Post Unavailable"), systemImage: "bubble.left")
            }
        }
        .listStyle(.plain)
        .navigationTitle(prefs.term("Post")).navigationBarTitleDisplayMode(.inline)
        .task(id: id) { await store.load(feed) }
        .refreshable { await store.refresh(feed) }
    }
}

struct Profile: View {
    let person: Person
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs
    @State private var confirm = false
    @Environment(\.dynamicTypeSize) private var type
    private var isMe: Bool { person.id == store.library.me.id }
    private var following: Bool { store.library.following.contains(person.id) }

    var body: some View {
        let feed = Feed.profile(person.id)
        List {
            VStack(alignment: .leading, spacing: 10) {
                let layout =
                    type.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(alignment: .bottom))
                layout {
                    Avatar(person: person, size: 86)
                        .padding(4)
                        .background(
                            .background, in: .rect(cornerRadius: prefs.enabled("square_avatars") ? 18 : 47)
                        )
                        .shadow(color: .black.opacity(0.09), radius: 5, y: 2)
                    if !type.isAccessibilitySize { Spacer() }
                    HStack {
                        if let reader = store.reader {
                            Button("Open Profile") {
                                if let url = TimelineReader.address(.profile(person.id), library: store.library) {
                                    reader.open(url)
                                }
                            }.buttonStyle(.glassProminent)
                        } else if isMe {
                            Button("Compose") { store.compose() }
                                .buttonStyle(.glassProminent)
                        } else {
                            if !prefs.enabled("hide_message_button") {
                                NavigationLink(value: Route.chat(store.conversation(with: person))) {
                                    Label("Message", systemImage: "envelope").labelStyle(.iconOnly)
                                }.buttonStyle(.glass)
                            }
                            Button(following ? "Following" : "Follow") {
                                if following || prefs.enabled("follow_confirm") {
                                    confirm = true
                                } else {
                                    follow()
                                }
                            }
                            .disabled(store.changing.contains(person.id)).buttonStyle(.glassProminent)
                            .tint(following ? Color.secondary : prefs.accent)
                        }
                    }
                }
                .padding(.top, 72)
                VStack(alignment: .leading, spacing: 2) {
                    Byline(person: person, font: .system(.title2, design: .rounded, weight: .bold))
                    Text(person.handle).foregroundStyle(.secondary)
                }
                if let bio = person.description, !bio.isEmpty { Text(bio).textSelection(.enabled) }
                if let location = person.location, !location.isEmpty, prefs.enabled("show_account_location") {
                    Label(location, systemImage: "mappin.and.ellipse").font(.subheadline).foregroundStyle(
                        .secondary)
                }
                if let date = person.createdAt {
                    Label("Joined \(date.formatted(.dateTime.month(.wide).year()))", systemImage: "calendar")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                if let metrics = person.publicMetrics {
                    HStack {
                        Text(format(metrics.followingCount)).bold()
                        Text("Following").foregroundStyle(.secondary)
                        Text(format(metrics.followersCount)).bold()
                        Text("Followers").foregroundStyle(.secondary)
                    }.font(.subheadline)
                }
            }.padding(.bottom, 12)
                .listRowBackground(
                    VStack(spacing: 0) {
                        CloudBanner().frame(height: 124)
                        Spacer(minLength: 0)
                    }
                )
                .listRowInsets(.init(top: 0, leading: 18, bottom: 0, trailing: 18))
            if isMe {
                NavigationLink(value: Route.likes) {
                    Label("Likes", systemImage: "heart.fill").foregroundStyle(.pink)
                }
            }
            Section(prefs.term("Posts")) { FeedRows(feed: feed) }
        }
        .listStyle(.plain)
        .navigationTitle(isMe ? "My Profile" : person.name).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isMe {
                Button("Settings", systemImage: "gearshape") { store.settings = true }
            } else {
                Menu {
                    let muted = store.library.muted.contains(person.id)
                    Button(
                        muted ? "Unmute on Home" : "Mute on Home",
                        systemImage: muted ? "speaker.wave.2" : "speaker.slash"
                    ) {
                        if muted {
                            store.library.muted.remove(person.id)
                        } else {
                            store.library.muted.insert(person.id)
                        }
                        store.persist()
                    }
                    Button("Copy Username", systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = person.handle
                    }
                    if prefs.enabled("copy_profile_info") {
                        Button("Copy Profile Details", systemImage: "person.text.rectangle") {
                            UIPasteboard.general.string = [
                                person.name, person.handle, person.description, person.location,
                                person.createdAt?.formatted(),
                            ].compactMap { $0 }.joined(separator: "\n")
                        }
                    }
                } label: {
                    Label("Profile Actions", systemImage: "ellipsis")
                }
            }
        }
        .confirmationDialog(
            (following ? "Unfollow " : "Follow ") + person.handle + "?", isPresented: $confirm,
            titleVisibility: .visible
        ) {
            Button(following ? "Unfollow" : "Follow") { follow() }
        }
        .task(id: person.id) { await store.load(feed) }
        .refreshable { await store.refresh(feed) }
    }

    private func format(_ n: Int?) -> String {
        prefs.enabled("show_unrounded_counts")
            ? (n ?? 0).formatted() : (n ?? 0).formatted(.number.notation(.compactName))
    }

    private func follow() { Task { await store.follow(person) } }
}

struct Search: View {
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs
    @State private var query = ""
    @State private var submitted = ""

    private var people: [Person] {
        var seen = Set<String>()
        return store.library.posts.values.map(\.author).filter {
            !$0.id.isEmpty && seen.insert($0.id).inserted && $0.id != store.library.me.id
                && (query.isEmpty || ($0.name + " " + $0.handle).localizedCaseInsensitiveContains(query))
        }.sorted { $0.name < $1.name }
    }

    var body: some View {
        List {
            if submitted.isEmpty && !prefs.enabled("no_history") && !store.library.history.isEmpty {
                Section {
                    ForEach(store.library.history, id: \.self) { term in
                        Button(term, systemImage: "clock") {
                            query = term
                            submit()
                        }
                    }
                } header: {
                    HStack {
                        Text("Recent Searches")
                        Spacer()
                        Button("Clear") {
                            store.library.history = []
                            store.persist()
                        }
                    }
                }
            }
            if !people.isEmpty {
                Section("People") {
                    ForEach(people.prefix(6)) { person in
                        NavigationLink(value: Route.profile(person)) {
                            HStack {
                                Avatar(person: person)
                                VStack(alignment: .leading) {
                                    Byline(person: person)
                                    Text(person.handle).foregroundStyle(.secondary).font(.subheadline)
                                }
                            }
                        }
                    }
                }
            }
            if !submitted.isEmpty {
                Section(prefs.term("Posts")) { FeedRows(feed: .search(submitted)) }
            } else if !query.isEmpty {
                Button("Search for “\(query)”", systemImage: "magnifyingglass") { submit() }
            } else if people.isEmpty {
                ContentUnavailableView(
                    "Search", systemImage: "magnifyingglass",
                    description: Text(prefs.term("Find recent posts by keyword or hashtag.")))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(alignment: .top) { SkyHeader() }
        .navigationTitle("Search")
        .searchable(
            text: $query, placement: .navigationBarDrawer(displayMode: .always),
            prompt: prefs.term("People and posts")
        )
        .textInputAutocapitalization(.never)
        .onSubmit(of: .search) { submit() }
        .onChange(of: query) { _, new in
            if new.trimmingCharacters(in: .whitespacesAndNewlines) != submitted { submitted = "" }
        }
        .task(id: submitted) {
            if !submitted.isEmpty { await store.load(.search(submitted)) }
        }
    }

    private func submit() {
        submitted = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !submitted.isEmpty, !prefs.enabled("no_history") else { return }
        store.library.history = [submitted] + store.library.history.filter { $0 != submitted }.prefix(9)
        store.persist()
    }
}

struct Inbox: View {
    @Environment(Store.self) private var store
    @State private var query = ""
    var body: some View {
        let chats = store.library.chats.filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)
        }
        List(chats) { chat in
            NavigationLink(value: Route.chat(chat)) {
                HStack(spacing: 12) {
                    Avatar(person: chat.peers.first ?? .unknown, size: 52)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(chat.title).font(.headline)
                            Spacer()
                            Text(chat.messages.last?.date.shortTime(now: .now) ?? "").font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        Text(chat.messages.last?.text ?? "").foregroundStyle(.secondary).lineLimit(2)
                    }
                }.padding(.vertical, 5)
            }
        }.listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(alignment: .top) { SkyHeader() }
            .navigationTitle("Messages")
            .searchable(
                text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search conversations"
            )
            .overlay {
                if store.chatLoading && chats.isEmpty {
                    ProgressView()
                } else if chats.isEmpty {
                    ContentUnavailableView(
                        "No Conversations", systemImage: "envelope",
                        description: Text("Start a message from someone’s profile."))
                }
            }
            .task { await store.loadChats() }
            .refreshable { await store.loadChats(refresh: true) }
    }
}

struct Conversation: View {
    let chat: Chat
    @Environment(Store.self) private var store
    @Environment(Preferences.self) private var prefs
    @State private var text = ""
    @State private var sending = false
    @State private var conversationID: String?
    var body: some View {
        let current = store.library.chats.first { $0.id == (conversationID ?? chat.id) } ?? chat
        ScrollView {
            LazyVStack(spacing: 10) {
                ForEach(current.messages) { message in
                    let mine = message.sender == store.library.me.id
                    VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
                        if !mine && current.peers.count > 1,
                            let name = current.peers.first(where: { $0.id == message.sender })?.name
                        {
                            Text(name).font(.caption).foregroundStyle(.secondary)
                        }
                        Text(message.text).textSelection(.enabled)
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .background(
                                (mine ? prefs.accent : Color(.secondarySystemBackground)).gradient,
                                in: .rect(cornerRadius: 20)
                            )
                            .foregroundStyle(mine ? .white : Color.primary)
                        Text(message.date, style: .time).font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(mine ? .leading : .trailing, 46)
                    .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
                }
            }.padding()
        }
        .defaultScrollAnchor(.bottom)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(chat.title).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if current.peers.count == 1, let peer = current.peers.first {
                ToolbarItem(placement: .principal) {
                    NavigationLink(value: Route.profile(peer)) {
                        HStack(spacing: 8) {
                            Avatar(person: peer, size: 32)
                            Text(peer.name).font(.headline).lineLimit(1)
                            Image(systemName: "chevron.forward").font(.caption.weight(.medium)).foregroundStyle(
                                .secondary)
                        }
                    }.buttonStyle(.plain).accessibilityLabel("View \(peer.name)’s profile")
                }
            }
        }
        .safeAreaBar(edge: .bottom) {
            HStack(alignment: .bottom) {
                TextField(store.sample ? "Local message" : "Message", text: $text, axis: .vertical)
                    .lineLimit(1...5).padding(12).glassEffect()
                Button("Send", systemImage: "arrow.up") {
                    sending = true
                    Task {
                        let original = text
                        if let id = await store.send(original, to: current) {
                            conversationID = id
                            if text == original { text = "" }
                        }
                        sending = false
                    }
                }.buttonStyle(.glassProminent).buttonBorderShape(.circle).controlSize(.large).labelStyle(.iconOnly)
                    .disabled(sending || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.padding(.horizontal).padding(.vertical, 6)
        }
    }
}
