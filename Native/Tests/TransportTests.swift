import XCTest

@testable import NeoFreeBird

@MainActor
final class TransportTests: XCTestCase {
    private var session: Session {
        Session(
            user: Person(id: "123", name: "Test", username: "test"),
            credentials: Credentials(clientID: "example", access: "fixture", expires: .distantFuture))
    }

    func testReadAndPaginate() async throws {
        let client = XClient(session: session) { request in
            let url = try XCTUnwrap(request.url)
            XCTAssertEqual(url.host, "api.x.com")
            XCTAssertEqual(url.path, "/2/users/123/timelines/reverse_chronological")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture")
            let params = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
            XCTAssertEqual(params?.first { $0.name == "pagination_token" }?.value, "next")
            return Data(#"{"meta":{"result_count":0}}"#.utf8)
        }
        let page = try await client.page(.home, token: "next", conversation: nil)
        XCTAssertNil(page.meta?.nextToken)
    }

    func testUploadAndPublishReply() async throws {
        var requests = [URLRequest]()
        let client = XClient(session: session) { request in
            requests.append(request)
            let id = requests.count == 1 ? "10" : "20"
            return Data(#"{"data":{"id":"\#(id)"}}"#.utf8)
        }
        let id = try await client.publish(Draft(text: "Reply", reply: "777", photos: [Data([1, 2, 3])]))
        XCTAssertEqual(id, "20")
        XCTAssertEqual(requests.compactMap { $0.url?.path }, ["/2/media/upload", "/2/tweets"])
        let request = try XCTUnwrap(requests.last)
        XCTAssertEqual(request.httpMethod, "POST")
        let payload = try XCTUnwrap(
            JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        XCTAssertEqual(payload["text"] as? String, "Reply")
        XCTAssertEqual(payload["reply"] as? [String: String], ["in_reply_to_tweet_id": "777"])
        XCTAssertEqual(payload["media"] as? [String: [String]], ["media_ids": ["10"]])
    }

    func testServerErrorDoesNotCreateBookmark() async throws {
        let client = XClient(session: session) { _ in Data(#"{"errors":[{"detail":"Unavailable"}]}"#.utf8) }
        let store = Store(isolated: true)
        try store.switchAccount(client)
        await store.react(.bookmark, "7")
        XCTAssertTrue(store.library.saved.isEmpty)
        XCTAssertTrue(store.library.posts.isEmpty)
        XCTAssertEqual(store.error, "Unavailable")
    }
}
