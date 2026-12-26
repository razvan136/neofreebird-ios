import Foundation

// Decode expansions separately so missing/deleted quotes never break a page.
struct XPage: Decodable {
    struct Record: Decodable {
        struct Reference: Decodable {
            let type: String
            let id: String
        }
        struct MediaKeys: Decodable {
            let mediaKeys: [String]?
            let pollIds: [String]?
        }
        struct Entities: Decodable {
            struct Link: Decodable {
                let url: String
                let expandedUrl: String?
            }
            let urls: [Link]?
        }
        struct Note: Decodable {
            let text: String
            let entities: Entities?
        }
        let id: String
        let text: String
        let authorId: String?
        let conversationId: String?
        let createdAt: Date?
        let publicMetrics: Counts?
        let attachments: MediaKeys?
        let referencedTweets: [Reference]?
        let entities: Entities?
        let noteTweet: Note?
        let possiblySensitive: Bool?

        func reference(_ type: String) -> String? { referencedTweets?.first { $0.type == type }?.id }
    }
    struct Media: Decodable {
        struct Variant: Decodable {
            let url: URL
            let bitRate: Int?
            let contentType: String
        }
        let mediaKey: String
        let previewImageUrl: URL?
        let url: URL?
        let altText: String?
        let variants: [Variant]?

        var attachment: Attachment {
            let best = variants?.filter { $0.contentType == "video/mp4" }
                .max { ($0.bitRate ?? 0) < ($1.bitRate ?? 0) }
            return Attachment(image: url ?? previewImageUrl, movie: best?.url, alt: altText)
        }
    }
    struct PollData: Decodable {
        let id: String
        let options: [Poll.Option]
        let votingStatus: String?
    }
    struct Includes: Decodable {
        let users: [Person]?
        let tweets: [Record]?
        let media: [Media]?
        let polls: [PollData]?
    }
    struct Meta: Decodable { let nextToken: String? }
    var data: [Record]?
    var includes: Includes?
    var meta: Meta?

    func post(_ item: Record) -> Post {
        let source = includes?.tweets?.first { $0.id == item.reference("retweeted") } ?? item
        let author = includes?.users?.first { $0.id == source.authorId } ?? .unknown
        let by = source.id == item.id ? nil : includes?.users?.first { $0.id == item.authorId }?.name
        let media = (source.attachments?.mediaKeys ?? []).compactMap { key in
            includes?.media?.first { $0.mediaKey == key }?.attachment
        }
        let poll = includes?.polls?.first { $0.id == source.attachments?.pollIds?.first }
        var text = source.noteTweet?.text ?? source.text
        var links = [String: String]()
        for link in source.noteTweet?.entities?.urls ?? source.entities?.urls ?? [] {
            guard let expanded = link.expandedUrl else { continue }
            if !media.isEmpty
                && (expanded.contains("/status/\(source.id)/photo/")
                    || expanded.contains("/status/\(source.id)/video/"))
            {
                text = text.replacingOccurrences(of: link.url, with: "")
            } else {
                links[link.url] = expanded
            }
        }
        return Post(
            id: source.id, author: author, text: text.trimmingCharacters(in: .whitespacesAndNewlines),
            date: source.createdAt ?? .now, metrics: source.publicMetrics ?? Counts(),
            attachments: media, replyTo: source.reference("replied_to"), quote: source.reference("quoted"),
            repostedBy: by, poll: poll.map { Poll(options: $0.options, votingStatus: $0.votingStatus) },
            sensitive: source.possiblySensitive ?? false, links: links, conversation: source.conversationId)
    }
}

struct DMPage: Decodable {
    struct Event: Decodable {
        let id: String
        let senderId: String?
        let participantIds: [String]?
        let dmConversationId: String
        let createdAt: Date
        let text: String?
    }
    struct Includes: Decodable { var users: [Person]? }
    var includes: Includes?
    var data: [Event]?

    func conversations(me: String) -> [Chat] {
        Dictionary(grouping: data ?? [], by: \.dmConversationId).compactMap { id, events -> Chat? in
            let participants = Set(events.flatMap { $0.participantIds ?? [] } + events.compactMap(\.senderId))
            let people = includes?.users?.filter { $0.id != me && participants.contains($0.id) } ?? []
            let messages = events.compactMap { event -> Message? in
                guard let sender = event.senderId else { return nil }
                return Message(
                    id: event.id, sender: sender, text: event.text ?? "Attachment", date: event.createdAt)
            }.sorted { $0.date < $1.date }
            return messages.isEmpty ? nil : Chat(id: id, peers: people, messages: messages)
        }.sorted { ($0.messages.last?.date ?? .distantPast) > ($1.messages.last?.date ?? .distantPast) }
    }
}
