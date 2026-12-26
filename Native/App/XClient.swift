import Foundation

@MainActor
final class XClient {
    private(set) var session: Session
    private var renewal: Task<Credentials, Error>?
    private var active = true

    private let transport: @MainActor (URLRequest) async throws -> Data

    init(session: Session, transport: @escaping @MainActor (URLRequest) async throws -> Data = XClient.perform) {
        self.session = session
        self.transport = transport
    }

    nonisolated static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer().decode(String.self)
            if let date = try? Date(value, strategy: .iso8601.time(includingFractionalSeconds: true)) {
                return date
            }
            return try Date(value, strategy: .iso8601)
        }
        return decoder
    }

    private static let personFields =
        "name,username,description,location,profile_image_url,verified,public_metrics,created_at"

    // Never leave authenticated feed and DM responses in the shared disk cache.
    nonisolated private static let apiSession = URLSession(configuration: .ephemeral)

    nonisolated static func perform(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await apiSession.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200...299: return data
        case 401: throw ClientError("Your session has expired. Sign out and reconnect to X.")
        case 402: throw ClientError("This request needs X API credits.")
        case 403: throw ClientError("X denied this request. Check your app’s permissions and API access.")
        case 429: throw ClientError("You’ve reached the X API limit. Try again later.")
        default:
            let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            let detail = payload?["detail"] as? String ?? payload?["error_description"] as? String
            throw ClientError(detail ?? "X couldn’t complete this request (\(status)).")
        }
    }

    static func connect(_ credentials: Credentials) async throws -> XClient {
        struct Account: Decodable { var data: Person }
        let url = URL(string: "https://api.x.com/2/users/me")!
            .appending(queryItems: [.init(name: "user.fields", value: personFields)])
        var request = URLRequest(url: url)
        request.setValue("Bearer " + credentials.access, forHTTPHeaderField: "Authorization")
        let account = try decoder.decode(Account.self, from: await perform(request))
        let session = Session(user: account.data, credentials: credentials)
        try session.save()
        return XClient(session: session)
    }

    func signOut() throws {
        try Session.remove()
        active = false
        renewal?.cancel()
    }

    private func access() async throws -> String {
        guard active else { throw CancellationError() }
        let token = session.credentials
        if token.expires > Date.now.addingTimeInterval(60) { return token.access }
        guard let refresh = token.refresh else { throw ClientError("Reconnect your account to continue.") }
        if let renewal { return try await renewal.value.access }
        let task = Task {
            let new = try await Credentials.request(
                token.clientID,
                fields: [
                    "grant_type": "refresh_token", "refresh_token": refresh,
                ])
            try Task.checkCancellation()
            guard self.active else { throw CancellationError() }
            self.session.credentials = new
            try self.session.save()
            return new
        }
        renewal = task
        defer { renewal = nil }
        return try await task.value.access
    }

    @discardableResult
    private func call(
        _ path: String, _ method: String = "GET", query: [String: String] = [:],
        body: [String: Any]? = nil
    ) async throws -> Data {
        let url = URL(string: "https://api.x.com/2/")!.appending(path: path)
            .appending(queryItems: query.map { .init(name: $0.key, value: $0.value) })
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = method
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let bearer = try await access()
        try Task.checkCancellation()
        guard active else { throw CancellationError() }
        request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization")
        let data = try await transport(request)
        guard active else { throw CancellationError() }
        if let result = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            result["data"] == nil, let errors = result["errors"] as? [[String: Any]], let first = errors.first
        {
            throw ClientError(
                first["detail"] as? String ?? first["message"] as? String ?? "X rejected this request.")
        }
        return data
    }

    func page(_ feed: Feed, token: String?, conversation: String?) async throws -> XPage {
        let user = "users/\(session.user.id)"
        let path: String
        var query = [
            "tweet.fields":
                "created_at,public_metrics,entities,author_id,attachments,referenced_tweets,conversation_id,note_tweet,possibly_sensitive",
            "user.fields": Self.personFields + ",connection_status",
            "media.fields": "type,url,preview_image_url,alt_text,variants",
            "poll.fields": "options,voting_status",
            "expansions":
                "author_id,attachments.media_keys,attachments.poll_ids,referenced_tweets.id,referenced_tweets.id.author_id",
            "max_results": "25",
        ]
        switch feed {
        case .home: path = user + "/timelines/reverse_chronological"
        case .mentions: path = user + "/mentions"
        case .saved: path = user + "/bookmarks"
        case .likes: path = user + "/liked_tweets"
        case .profile(let id): path = "users/\(id)/tweets"
        case .search(let term):
            path = "tweets/search/recent"
            query["query"] = term
        case .replies(let id):
            path = "tweets/search/recent"
            query["query"] = "conversation_id:\(conversation ?? id) is:reply"
        }
        query[path == "tweets/search/recent" ? "next_token" : "pagination_token"] = token
        let data = try await call(path, query: query)
        let page = try Self.decoder.decode(XPage.self, from: data)
        guard page.data != nil || page.meta != nil else { throw ClientError("This feed is unavailable.") }
        return page
    }

    func react(_ action: Reaction, id: String, remove: Bool) async throws {
        let path = "users/\(session.user.id)/" + action.rawValue
        if remove {
            try await call(path + "/" + id, "DELETE")
        } else {
            try await call(path, "POST", body: ["tweet_id": id])
        }
    }

    func publish(_ draft: Draft) async throws -> String {
        struct Result: Decodable {
            struct Item: Decodable { var id: String }
            var data: Item
        }
        var payload: [String: Any] = [:]
        if !draft.content.isEmpty { payload["text"] = draft.content }
        if let parent = draft.reply { payload["reply"] = ["in_reply_to_tweet_id": parent] }
        payload["quote_tweet_id"] = draft.quote
        var ids = [String]()
        for image in draft.photos {
            let data = try await call(
                "media/upload", "POST",
                body: [
                    "media_category": "tweet_image", "media": image.base64EncodedString(),
                    "media_type": "image/jpeg",
                ])
            ids.append(try Self.decoder.decode(Result.self, from: data).data.id)
        }
        if !ids.isEmpty { payload["media"] = ["media_ids": ids] }
        let data = try await call("tweets", "POST", body: payload)
        return try Self.decoder.decode(Result.self, from: data).data.id
    }

    func delete(_ id: String) async throws { try await call("tweets/" + id, "DELETE") }

    func follow(_ id: String, remove: Bool) async throws {
        let path = "users/\(session.user.id)/following"
        if remove {
            try await call(path + "/" + id, "DELETE")
        } else {
            try await call(path, "POST", body: ["target_user_id": id])
        }
    }

    func chats() async throws -> [Chat] {
        let data = try await call(
            "dm_events",
            query: [
                "dm_event.fields": "created_at,sender_id,participant_ids,dm_conversation_id,text",
                "expansions": "sender_id,participant_ids", "event_types": "MessageCreate",
                "user.fields": Self.personFields, "max_results": "100",
            ])
        return try Self.decoder.decode(DMPage.self, from: data).conversations(me: session.user.id)
    }

    func send(_ text: String, chat: Chat) async throws -> String {
        struct Response: Decodable {
            struct Item: Decodable { let dmConversationId: String }
            let data: Item
        }
        let path = chat.id.hasPrefix("new:") ? "with/" + String(chat.id.dropFirst(4)) : chat.id
        let data = try await call("dm_conversations/\(path)/messages", "POST", body: ["text": text])
        return try Self.decoder.decode(Response.self, from: data).data.dmConversationId
    }
}
