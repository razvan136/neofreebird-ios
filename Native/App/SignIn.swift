import AuthenticationServices
import CryptoKit
import Foundation
import Security

struct ClientError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct Authorization {
    // An app operator can supply one public OAuth client ID at build time.
    // Neither mode requires a client secret on the device.
    static var configuredClientID: String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "NeoFreeBirdXClientID") as? String else {
            return nil
        }
        let id = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return id.isEmpty || id.hasPrefix("$(") ? nil : id
    }

    static let redirect = "neofreebird://oauth/callback"
    static let scopes =
        "tweet.read tweet.write users.read follows.read follows.write like.read like.write bookmark.read bookmark.write dm.read dm.write media offline.access"
    let clientID: String
    let state = UUID().uuidString
    let verifier = UUID().uuidString + UUID().uuidString

    var url: URL {
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return URL(string: "https://x.com/i/oauth2/authorize")!.appending(queryItems: [
            .init(name: "response_type", value: "code"), .init(name: "client_id", value: clientID),
            .init(name: "redirect_uri", value: Self.redirect), .init(name: "scope", value: Self.scopes),
            .init(name: "state", value: state), .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"),
        ])
    }

    func code(from url: URL) throws -> String {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard url.scheme == "neofreebird", url.host == "oauth", url.path == "/callback",
            items.first(where: { $0.name == "state" })?.value == state,
            let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty
        else {
            throw ClientError("X didn’t complete sign-in. Please try again.")
        }
        return code
    }

    func exchange(_ url: URL) async throws -> Credentials {
        try await Credentials.request(
            clientID,
            fields: [
                "grant_type": "authorization_code", "code": try code(from: url),
                "redirect_uri": Self.redirect, "code_verifier": verifier,
            ])
    }
}

struct Credentials: Codable {
    var clientID: String
    var access: String
    var refresh: String?
    var expires: Date

    static func request(_ client: String, fields: [String: String]) async throws -> Credentials {
        struct Response: Decodable {
            let accessToken: String
            let refreshToken: String?
            let expiresIn: Int
        }
        var request = URLRequest(url: URL(string: "https://api.x.com/2/oauth2/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let values = fields.merging(["client_id": client]) { _, new in new }
        let form = values.map { key, value in
            let encoded = value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            return "\(key)=\(encoded)"
        }.joined(separator: "&")
        request.httpBody = Data(form.utf8)
        let data = try await XClient.perform(request)
        let response = try XClient.decoder.decode(Response.self, from: data)
        return Credentials(
            clientID: client, access: response.accessToken,
            refresh: response.refreshToken ?? fields["refresh_token"],
            expires: .now.addingTimeInterval(Double(response.expiresIn)))
    }
}

struct Session: Codable {
    let user: Person
    var credentials: Credentials

    private static var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: "current",
            kSecAttrService as String: "com.razvan136.NeoFreeBird.session",
        ]
    }

    static func load() -> Self? {
        var query = Self.query
        query[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess,
            let data = value as? Data
        else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    func save() throws {
        let fields: [String: Any] = [
            kSecValueData as String: try JSONEncoder().encode(self),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(Self.query as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(Self.query.merging(fields) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw ClientError("Couldn’t save your session in Keychain.") }
    }

    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw ClientError("Couldn’t remove your session from Keychain.")
        }
    }
}
