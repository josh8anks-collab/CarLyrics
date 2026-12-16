import AuthenticationServices
import CryptoKit
import Foundation
import SwiftUI

enum AuthError: LocalizedError {
    case missingClientID
    case denied(String)
    case invalidCallback
    case tokenRejected
    case notSignedIn
    case http(Int, String)

    var errorDescription: String? {
        switch self {
        case .missingClientID: return "Paste your Spotify Client ID first."
        case .denied(let reason): return "Spotify sign-in was cancelled or denied (\(reason))."
        case .invalidCallback: return "Spotify sent back an unexpected response. Try again."
        case .tokenRejected: return "Spotify rejected the sign-in. Sign in again."
        case .notSignedIn: return "You're signed out of Spotify."
        case .http(let code, let body):
            if body.contains("redirect") {
                return "Spotify says the redirect URI doesn't match. Add \(SpotifyAuth.redirectURI) to your app in the Spotify developer dashboard."
            }
            return "Spotify sign-in failed (\(code)): \(body)"
        }
    }
}

/// Spotify sign-in with Authorization Code + PKCE (no client secret stored in the app).
@MainActor
final class SpotifyAuth: ObservableObject {
    static let redirectURI = "carlyrics://callback"
    static let callbackScheme = "carlyrics"
    static let scopes = "user-read-playback-state user-read-currently-playing user-modify-playback-state"
    private static let refreshTokenKey = "spotifyRefreshToken"
    private static let clientIDKey = "spotifyClientID"

    @Published private(set) var isSignedIn: Bool
    @Published var clientID: String {
        didSet { UserDefaults.standard.set(clientID, forKey: Self.clientIDKey) }
    }

    private var accessToken: String?
    private var accessTokenExpiry = Date.distantPast
    private var refreshTask: Task<String, Error>?

    init() {
        clientID = UserDefaults.standard.string(forKey: Self.clientIDKey) ?? ""
        isSignedIn = Keychain.read(Self.refreshTokenKey) != nil
    }

    private var trimmedClientID: String { clientID.trimmingCharacters(in: .whitespacesAndNewlines) }

    func signIn(using webAuth: WebAuthenticationSession) async throws {
        guard !trimmedClientID.isEmpty else { throw AuthError.missingClientID }
        let verifier = PKCE.makeVerifier()
        let state = UUID().uuidString

        var components = URLComponents(string: "https://accounts.spotify.com/authorize")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: trimmedClientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: PKCE.challenge(for: verifier)),
            URLQueryItem(name: "scope", value: Self.scopes),
            URLQueryItem(name: "state", value: state),
        ]

        let callback = try await webAuth.authenticate(using: components.url!, callbackURLScheme: Self.callbackScheme)
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let error = items.first(where: { $0.name == "error" })?.value { throw AuthError.denied(error) }
        guard items.first(where: { $0.name == "state" })?.value == state,
              let code = items.first(where: { $0.name == "code" })?.value else { throw AuthError.invalidCallback }

        let token = try await requestToken([
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": Self.redirectURI,
            "client_id": trimmedClientID,
            "code_verifier": verifier,
        ])
        store(token)
        isSignedIn = true
    }

    func signOut() {
        Keychain.delete(Self.refreshTokenKey)
        accessToken = nil
        accessTokenExpiry = .distantPast
        isSignedIn = false
    }

    /// Returns a valid access token, refreshing it if needed.
    func validAccessToken() async throws -> String {
        if let token = accessToken, accessTokenExpiry > Date().addingTimeInterval(60) { return token }
        if let refreshTask { return try await refreshTask.value }
        let task = Task { try await self.refresh() }
        refreshTask = task
        defer { refreshTask = nil }
        return try await task.value
    }

    func invalidateAccessToken() {
        accessToken = nil
    }

    private func refresh() async throws -> String {
        guard let refreshToken = Keychain.read(Self.refreshTokenKey) else { throw AuthError.notSignedIn }
        do {
            let token = try await requestToken([
                "grant_type": "refresh_token",
                "refresh_token": refreshToken,
                "client_id": trimmedClientID,
            ])
            store(token)
            return token.accessToken
        } catch AuthError.tokenRejected {
            signOut()
            throw AuthError.notSignedIn
        }
    }

    private func store(_ token: TokenResponse) {
        accessToken = token.accessToken
        accessTokenExpiry = Date().addingTimeInterval(TimeInterval(token.expiresIn))
        if let refresh = token.refreshToken { Keychain.save(refresh, for: Self.refreshTokenKey) }
    }

    private struct TokenResponse: Decodable {
        let accessToken: String
        let expiresIn: Int
        let refreshToken: String?
    }

    private func requestToken(_ form: [String: String]) async throws -> TokenResponse {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(Self.formEncode(form).utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        guard (200..<300).contains(status) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            if status == 400 && body.contains("invalid_grant") { throw AuthError.tokenRejected }
            throw AuthError.http(status, body)
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(TokenResponse.self, from: data)
    }

    static func formEncode(_ form: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return form.sorted { $0.key < $1.key }.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
    }
}

enum PKCE {
    static func makeVerifier() -> String {
        let characters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        var generator = SystemRandomNumberGenerator()
        return String((0..<64).map { _ in characters.randomElement(using: &generator)! })
    }

    static func challenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// Minimal Keychain wrapper. Readable after first unlock so background refresh works.
enum Keychain {
    private static let service = "CarLyrics"

    static func save(_ value: String, for key: String) {
        delete(key)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    static func read(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(_ key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
