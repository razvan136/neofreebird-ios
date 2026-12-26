import Foundation

struct Person: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let username: String
    var description: String?
    var location: String?
    var profileImageUrl: URL?
    var verified: Bool?
    var createdAt: Date?
    var publicMetrics: Counts?
    var samplePortrait: Int?
    var connectionStatus: [String]?

    var handle: String { "@" + username }
    static let unknown = Person(id: "", name: "Unavailable", username: "unknown")
}

struct Counts: Codable, Hashable {
    var replyCount: Int?
    var retweetCount: Int?
    var likeCount: Int?
    var quoteCount: Int?
    var impressionCount: Int?
    var followersCount: Int?
    var followingCount: Int?
}

struct Attachment: Codable, Hashable, Identifiable {
    var id = UUID()
    var image: URL?
    var movie: URL?
    var alt: String?
    var bundled: String?
    var jpeg: Data?
}

struct Poll: Codable, Hashable {
    struct Option: Codable, Hashable {
        var label: String
        var votes: Int
    }
    var options: [Option]
    var votingStatus: String?
}

struct Post: Codable, Identifiable, Hashable {
    let id: String
    var author: Person
    var text: String
    var date = Date()
    var metrics = Counts()
    var attachments = [Attachment]()
    var replyTo: String?
    var quote: String?
    var repostedBy: String?
    var poll: Poll?
    var sensitive = false
    var links = [String: String]()
    var conversation: String?

    func link(host: String) -> URL {
        URL(string: "https://\(host)")!.appending(path: "\(author.username)/status/\(id)")
    }
}

struct Message: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var sender: String
    var text: String
    var date = Date()
}

struct Chat: Codable, Identifiable, Hashable {
    var id: String
    var peers: [Person]
    var messages: [Message]
    var title: String { peers.isEmpty ? "Conversation" : peers.map(\.name).joined(separator: ", ") }
}

enum Feed: Hashable {
    case home, mentions, saved, likes
    case search(String)
    case profile(String)
    case replies(String)

    var empty: String {
        switch self {
        case .home: "No Posts to Show"
        case .mentions: "No Mentions Yet"
        case .saved: "No Bookmarks Yet"
        case .likes: "No Likes Yet"
        case .search: "No Results"
        case .profile: "No Posts Yet"
        case .replies: "No Replies Yet"
        }
    }
}

enum Reaction: String, Codable, CaseIterable {
    case like = "likes"
    case repost = "retweets"
    case bookmark = "bookmarks"
}

struct Draft: Identifiable, Equatable {
    var id = UUID()
    var text = ""
    var reply: String?
    var quote: String?
    var photos = [Data]()
    var content: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    var canSend: Bool { (!content.isEmpty || !photos.isEmpty) && text.count <= 280 }
}

struct Library: Codable {
    var me: Person
    var posts = [String: Post]()
    var home = [String]()
    var saved = [String]()
    var liked = [String]()
    var reposted = Set<String>()
    var following = Set<String>()
    var muted = Set<String>()
    var chats = [Chat]()
    var history = [String]()

    func has(_ action: Reaction, _ id: String) -> Bool {
        switch action {
        case .like: liked.contains(id)
        case .repost: reposted.contains(id)
        case .bookmark: saved.contains(id)
        }
    }

    mutating func toggle(_ action: Reaction, _ id: String) {
        let add = !has(action, id)
        switch action {
        case .bookmark:
            saved.removeAll { $0 == id }
            if add { saved.insert(id, at: 0) }
        case .repost:
            if add { reposted.insert(id) } else { reposted.remove(id) }
            let old = posts[id]?.metrics.retweetCount ?? 0
            posts[id]?.metrics.retweetCount = max(0, old + (add ? 1 : -1))
        case .like:
            liked.removeAll { $0 == id }
            if add { liked.insert(id, at: 0) }
            let old = posts[id]?.metrics.likeCount ?? 0
            posts[id]?.metrics.likeCount = max(0, old + (add ? 1 : -1))
        }
    }

    mutating func insert(_ post: Post) {
        posts[post.id] = post
        home.insert(post.id, at: 0)
        if let parent = post.replyTo {
            let old = posts[parent]?.metrics.replyCount ?? 0
            posts[parent]?.metrics.replyCount = old + 1
        }
    }

    static func sample() -> Library {
        let me = Person(
            id: "me", name: "Kai Lin", username: "kailin",
            description: "Weekends on the trail. Film in the fridge.", location: "Oakland, CA",
            publicMetrics: Counts(followersCount: 827, followingCount: 286), samplePortrait: 3)
        let mia = Person(
            id: "mia", name: "Mia Rivera", username: "miarivera",
            description: "Photographer on the California coast. Usually up before the sun.",
            location: "San Francisco", verified: true,
            publicMetrics: Counts(followersCount: 14280, followingCount: 284), samplePortrait: 0)
        let ben = Person(
            id: "ben", name: "Ben Park", username: "benpark",
            description: "Making a little magazine about cities.", location: "Seattle",
            publicMetrics: Counts(followersCount: 3516, followingCount: 442), samplePortrait: 1)
        let noa = Person(
            id: "noa", name: "Noa James", username: "noaj",
            description: "Ceramics, cycling, and very strong coffee.", location: "Berkeley",
            publicMetrics: Counts(followersCount: 2011, followingCount: 417), samplePortrait: 2)
        func ago(_ minutes: Double) -> Date { Date.now.addingTimeInterval(-60 * minutes) }
        let items = [
            Post(
                id: "1", author: mia, text: "The fog rolled in just as the sun came up. Worth the 5 a.m. alarm.",
                date: ago(3),
                metrics: Counts(
                    replyCount: 2, retweetCount: 38, likeCount: 482, quoteCount: 6, impressionCount: 12783),
                attachments: [
                    Attachment(alt: "The Golden Gate Bridge rising above the morning fog.", bundled: "Bridge.jpg")
                ]),
            Post(
                id: "2", author: ben,
                text:
                    "What’s one place in your city you’d put on a postcard? I’m collecting ideas for the next issue.",
                date: ago(14),
                metrics: Counts(replyCount: 1, retweetCount: 12, likeCount: 96, impressionCount: 3045)),
            Post(
                id: "3", author: noa,
                text: "Took the long way home and found a tiny bookshop that only sells cookbooks.", date: ago(29),
                metrics: Counts(retweetCount: 7, likeCount: 153, impressionCount: 4901)),
            Post(
                id: "4", author: me,
                text: "Saturday’s photo walk starts at the Ferry Building. Bring a roll of film and a jacket.",
                date: ago(82), metrics: Counts(replyCount: 1, likeCount: 31)),
            Post(
                id: "5", author: ben, text: "One camera for an entire summer. What are you taking?",
                date: ago(128), metrics: Counts(retweetCount: 4, likeCount: 58),
                poll: Poll(
                    options: [
                        .init(label: "35 mm", votes: 72), .init(label: "Mirrorless", votes: 33),
                        .init(label: "Just my phone", votes: 65),
                    ], votingStatus: "closed")),
            Post(id: "6", author: noa, text: "Saving this for the weekend ☀️", date: ago(172), quote: "7"),
            Post(
                id: "7", author: mia, text: "Just mapped out a new route through the Presidio. #PhotoWalk",
                date: ago(263), metrics: Counts(replyCount: 3, retweetCount: 6, likeCount: 114),
                repostedBy: ben.name),
            Post(
                id: "8", author: noa, text: "That light on the cables!", date: ago(1),
                metrics: Counts(likeCount: 8), replyTo: "1"),
            Post(
                id: "9", author: ben, text: "I’d love a print of this.", date: ago(2),
                metrics: Counts(likeCount: 5), replyTo: "1"),
            Post(id: "10", author: mia, text: "Sutro Baths, just before sunset.", date: ago(8), replyTo: "2"),
            Post(id: "11", author: noa, text: "@kailin I’m in! I’ll bring coffee.", date: ago(46), replyTo: "4"),
        ]
        let chats = [
            Chat(
                id: "m", peers: [mia],
                messages: [
                    Message(sender: me.id, text: "Did the fog clear?", date: ago(26)),
                    Message(sender: mia.id, text: "Just enough to see the bridge!", date: ago(4)),
                ]),
            Chat(
                id: "n", peers: [noa],
                messages: [
                    Message(sender: noa.id, text: "I have an extra roll of film if you need one.", date: ago(50))
                ]),
        ]
        return Library(
            me: me, posts: Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) }),
            home: items.prefix(7).map(\.id), saved: ["2", "7"], liked: ["3"], following: ["mia", "noa", "ben"],
            chats: chats)
    }
}
