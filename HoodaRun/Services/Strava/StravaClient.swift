import Foundation
import Observation
import Security

// MARK: - Configuration

enum StravaConfig {
    /// Public client ID from strava.com/settings/api (Info.plist → StravaClientID).
    static var clientID: String { Bundle.main.object(forInfoDictionaryKey: "StravaClientID") as? String ?? "" }

    /// Token proxy that holds the client secret server-side (Info.plist → StravaTokenURL).
    /// The secret never ships inside the app.
    static var tokenURL: URL {
        (Bundle.main.object(forInfoDictionaryKey: "StravaTokenURL") as? String).flatMap(URL.init(string:))
            ?? URL(string: "https://www.yashhooda.ai/api/hoodarun/strava-token")!
    }

    static let callbackScheme = "hoodarun"
    /// Strava app setting "Authorization Callback Domain" must be `yashhooda.ai`.
    static let redirectURI = "hoodarun://yashhooda.ai/strava"
    static let scope = "read,activity:write"

    static var isConfigured: Bool { !clientID.isEmpty && clientID != "YOUR_CLIENT_ID" }

    static var authorizeURL: URL {
        var c = URLComponents(string: "https://www.strava.com/oauth/mobile/authorize")!
        c.queryItems = [
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "approval_prompt", value: "auto"),
            URLQueryItem(name: "scope", value: scope)
        ]
        return c.url!
    }
}

struct StravaTokens: Codable, Equatable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var athleteID: Int
    var athleteName: String
    /// Only runs finished after this are auto-uploaded (no surprise backfill).
    var connectedAt: Date

    var needsRefresh: Bool { expiresAt.timeIntervalSinceNow < 300 }
}

enum StravaError: LocalizedError {
    case notConfigured, notConnected, denied, badCallback, missingScope
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "Strava isn't set up in this build yet."
        case .notConnected: return "Connect your Strava account first."
        case .denied: return "Strava access was declined."
        case .badCallback: return "Strava didn't return an authorization code."
        case .missingScope: return "Allow HoodaRun to upload activities to Strava (keep the activity permission checked)."
        case .http(let code, let body):
            if code == 429 { return "Strava is rate-limiting uploads. HoodaRun will retry later." }
            return "Strava error \(code): \(body.prefix(160))"
        }
    }
}

// MARK: - Keychain

enum Keychain {
    private static let service = "ai.yashhooda.hoodarun"

    private static func base(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func save(_ data: Data, account: String) {
        SecItemDelete(base(account) as CFDictionary)
        var item = base(account)
        item[kSecValueData as String] = data
        // Readable in the background after first unlock, so auto-upload works with the phone locked.
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    static func load(account: String) -> Data? {
        var query = base(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    static func delete(account: String) {
        SecItemDelete(base(account) as CFDictionary)
    }
}

// MARK: - Client

/// Strava OAuth + uploads. Tokens live in the Keychain; the client secret lives only on the token proxy.
@MainActor
@Observable
final class StravaClient {
    static let shared = StravaClient()

    private static let account = "strava.tokens"
    private(set) var tokens: StravaTokens? = StravaClient.loadTokens()
    var isConnected: Bool { tokens != nil }

    struct Upload: Decodable {
        let id: Int
        let status: String?
        let error: String?
        let activityId: Int?
    }

    private struct TokenResponse: Decodable {
        let accessToken: String
        let refreshToken: String
        let expiresAt: TimeInterval
        let athlete: Athlete?
        struct Athlete: Decodable {
            let id: Int
            let firstname: String?
            let lastname: String?
        }
    }

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    // MARK: Auth

    /// Finishes sign-in with the redirect URL from Strava's authorize page.
    func completeAuthorization(callback: URL) async throws {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if value("error") != nil { throw StravaError.denied }
        guard let code = value("code") else { throw StravaError.badCallback }
        guard (value("scope") ?? "").contains("activity:write") else { throw StravaError.missingScope }

        let r = try await tokenRequest(["grant_type": "authorization_code", "code": code])
        let name = [r.athlete?.firstname, r.athlete?.lastname].compactMap { $0 }.joined(separator: " ")
        store(StravaTokens(accessToken: r.accessToken, refreshToken: r.refreshToken,
                           expiresAt: Date(timeIntervalSince1970: r.expiresAt),
                           athleteID: r.athlete?.id ?? 0,
                           athleteName: name.isEmpty ? "Strava athlete" : name,
                           connectedAt: .now))
    }

    func validAccessToken() async throws -> String {
        guard var t = tokens else { throw StravaError.notConnected }
        guard t.needsRefresh else { return t.accessToken }
        do {
            let r = try await tokenRequest(["grant_type": "refresh_token", "refresh_token": t.refreshToken])
            t.accessToken = r.accessToken
            t.refreshToken = r.refreshToken
            t.expiresAt = Date(timeIntervalSince1970: r.expiresAt)
            store(t)
            return t.accessToken
        } catch StravaError.http(let code, _) where code == 400 || code == 401 {
            store(nil)   // access was revoked on strava.com
            throw StravaError.notConnected
        }
    }

    func disconnect() async {
        if let t = tokens {
            var req = URLRequest(url: URL(string: "https://www.strava.com/oauth/deauthorize")!)
            req.httpMethod = "POST"
            req.setValue("Bearer \(t.accessToken)", forHTTPHeaderField: "Authorization")
            _ = try? await URLSession.shared.data(for: req)
        }
        store(nil)
    }

    // MARK: Uploads

    func upload(file: Data, fileName: String, name: String?, description: String?, externalID: String) async throws -> Upload {
        let token = try await validAccessToken()
        let boundary = "HoodaRun-\(UUID().uuidString)"
        var req = URLRequest(url: URL(string: "https://www.strava.com/api/v3/uploads")!)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        var fields = ["data_type": "tcx", "external_id": externalID]
        if let name, !name.isEmpty { fields["name"] = name }
        if let description, !description.isEmpty { fields["description"] = description }
        req.httpBody = Multipart.body(boundary: boundary, fields: fields, file: file,
                                      fileField: "file", fileName: fileName, mimeType: "application/xml")
        let (data, resp) = try await URLSession.shared.data(for: req)
        try Self.check(resp, data)
        return try Self.decoder.decode(Upload.self, from: data)
    }

    func uploadStatus(_ id: Int) async throws -> Upload {
        let token = try await validAccessToken()
        var req = URLRequest(url: URL(string: "https://www.strava.com/api/v3/uploads/\(id)")!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await URLSession.shared.data(for: req)
        try Self.check(resp, data)
        return try Self.decoder.decode(Upload.self, from: data)
    }

    /// Polls until Strava finishes processing (about 20 s max; the rest is picked up on the next sync).
    func waitForActivity(_ upload: Upload) async throws -> Upload {
        var u = upload
        var tries = 0
        while u.activityId == nil, u.error == nil, tries < 10 {
            try await Task.sleep(for: .seconds(2))
            u = try await uploadStatus(u.id)
            tries += 1
        }
        return u
    }

    /// "… duplicate of activity 123" → 123
    nonisolated static func duplicateActivityID(_ error: String) -> Int? {
        guard error.localizedCaseInsensitiveContains("duplicate") else { return nil }
        return error.split(whereSeparator: { !$0.isNumber }).last.flatMap { Int($0) }
    }

    // MARK: Plumbing

    private func tokenRequest(_ body: [String: String]) async throws -> TokenResponse {
        guard StravaConfig.isConfigured else { throw StravaError.notConfigured }
        var req = URLRequest(url: StravaConfig.tokenURL)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        try Self.check(resp, data)
        return try Self.decoder.decode(TokenResponse.self, from: data)
    }

    private static func check(_ resp: URLResponse, _ data: Data) throws {
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw StravaError.http(code, String(data: data, encoding: .utf8) ?? "")
        }
    }

    private static func loadTokens() -> StravaTokens? {
        Keychain.load(account: account).flatMap { try? JSONDecoder().decode(StravaTokens.self, from: $0) }
    }

    private func store(_ t: StravaTokens?) {
        tokens = t
        if let t, let data = try? JSONEncoder().encode(t) {
            Keychain.save(data, account: Self.account)
        } else {
            Keychain.delete(account: Self.account)
        }
    }
}

enum Multipart {
    static func body(boundary: String, fields: [String: String], file: Data,
                     fileField: String, fileName: String, mimeType: String) -> Data {
        var d = Data()
        func add(_ s: String) { d.append(Data(s.utf8)) }
        for (k, v) in fields.sorted(by: { $0.key < $1.key }) {
            add("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(k)\"\r\n\r\n\(v)\r\n")
        }
        add("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(fileField)\"; filename=\"\(fileName)\"\r\nContent-Type: \(mimeType)\r\n\r\n")
        d.append(file)
        add("\r\n--\(boundary)--\r\n")
        return d
    }
}
