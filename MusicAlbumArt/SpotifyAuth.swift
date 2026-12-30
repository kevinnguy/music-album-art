import AuthenticationServices
import CryptoKit
import Foundation
import UIKit

/// Spotify sign-in: OAuth authorization code flow with PKCE (no client
/// secret) through `ASWebAuthenticationSession`. Access and refresh tokens
/// live in the Keychain; the access token is refreshed silently when it
/// expires, including from the CarPlay scene.
@MainActor
final class SpotifyAuth {
    enum AuthError: LocalizedError {
        case notConfigured
        case cancelled
        case invalidCallback
        case tokenRequestFailed(String)

        var errorDescription: String? {
            switch self {
            case .notConfigured:
                "Add your Spotify Client ID in Config.swift first (see README)."
            case .cancelled:
                "Spotify sign-in was cancelled."
            case .invalidCallback:
                "Spotify sign-in returned an unexpected response. Try again."
            case .tokenRequestFailed(let detail):
                "Spotify sign-in failed: \(detail)"
            }
        }
    }

    private enum Key {
        static let accessToken = "spotify.accessToken"
        static let refreshToken = "spotify.refreshToken"
        static let expiresAt = "spotify.expiresAt"
    }

    private struct TokenResponse: Decodable {
        var accessToken: String
        var expiresIn: Int
        var refreshToken: String?

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case expiresIn = "expires_in"
            case refreshToken = "refresh_token"
        }
    }

    private let presentationProvider = PresentationProvider()
    private var session: ASWebAuthenticationSession?

    /// Connected means we hold a refresh token; the access token may still
    /// need a silent refresh before use.
    var isConnected: Bool {
        Keychain.load(account: Key.refreshToken) != nil
    }

    func signIn() async throws {
        guard !Config.spotifyClientID.isEmpty else {
            throw AuthError.notConfigured
        }
        let verifier = Self.makeCodeVerifier()
        let challenge = Self.codeChallenge(for: verifier)
        let state = UUID().uuidString

        var components = URLComponents(
            string: "https://accounts.spotify.com/authorize")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: Config.spotifyClientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Config.spotifyRedirectURI),
            URLQueryItem(
                name: "scope", value: Config.spotifyScopes.joined(separator: " ")),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "state", value: state),
        ]

        let callbackURL = try await presentAuthorization(url: components.url!)
        guard let callback = URLComponents(
            url: callbackURL, resolvingAgainstBaseURL: false),
              callback.queryItems?.first(where: { $0.name == "state" })?.value == state,
              let code = callback.queryItems?.first(where: { $0.name == "code" })?.value
        else { throw AuthError.invalidCallback }

        let tokens = try await requestTokens(form: [
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": Config.spotifyRedirectURI,
            "client_id": Config.spotifyClientID,
            "code_verifier": verifier,
        ])
        store(tokens)
    }

    func signOut() {
        Keychain.delete(account: Key.accessToken)
        Keychain.delete(account: Key.refreshToken)
        Keychain.delete(account: Key.expiresAt)
    }

    /// A usable access token, refreshing first if the stored one has
    /// expired (or is about to). Nil when not connected or refresh fails.
    func validAccessToken() async -> String? {
        guard let refreshToken = Keychain.load(account: Key.refreshToken) else {
            return nil
        }
        if let accessToken = Keychain.load(account: Key.accessToken),
           let expiresAt = Keychain.load(account: Key.expiresAt)
               .flatMap(Double.init),
           Date().timeIntervalSince1970 < expiresAt - 60 {
            return accessToken
        }
        guard let tokens = try? await requestTokens(form: [
            "grant_type": "refresh_token",
            "refresh_token": refreshToken,
            "client_id": Config.spotifyClientID,
        ]) else { return nil }
        store(tokens, keepingRefreshToken: refreshToken)
        return tokens.accessToken
    }

    // MARK: - Internals

    private func store(_ tokens: TokenResponse, keepingRefreshToken: String? = nil) {
        Keychain.save(tokens.accessToken, account: Key.accessToken)
        if let refreshToken = tokens.refreshToken ?? keepingRefreshToken {
            Keychain.save(refreshToken, account: Key.refreshToken)
        }
        let expiresAt = Date().timeIntervalSince1970 + Double(tokens.expiresIn)
        Keychain.save(String(expiresAt), account: Key.expiresAt)
    }

    private func requestTokens(form: [String: String]) async throws -> TokenResponse {
        var request = URLRequest(
            url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue(
            "application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = form
            .map { "\(Self.formEncode($0.key))=\(Self.formEncode($0.value))" }
            .joined(separator: "&")
            .data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let detail = String(decoding: data, as: UTF8.self)
            throw AuthError.tokenRequestFailed(
                detail.isEmpty ? "token request refused" : detail)
        }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }

    private func presentAuthorization(url: URL) async throws -> URL {
        presentationProvider.anchor = Self.keyWindow()
        return try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: url, callbackURLScheme: "musicalbumart"
            ) { callbackURL, error in
                if let callbackURL {
                    continuation.resume(returning: callbackURL)
                } else if let error = error as? ASWebAuthenticationSessionError,
                          error.code == .canceledLogin {
                    continuation.resume(throwing: AuthError.cancelled)
                } else {
                    continuation.resume(
                        throwing: error ?? AuthError.invalidCallback)
                }
            }
            session.presentationContextProvider = presentationProvider
            self.session = session
            if !session.start() {
                continuation.resume(throwing: AuthError.invalidCallback)
            }
        }
    }

    private static func keyWindow() -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let window = scenes
            .flatMap(\.windows)
            .first(where: \.isKeyWindow) ?? scenes.first?.windows.first
        return window ?? ASPresentationAnchor()
    }

    private static func makeCodeVerifier() -> String {
        let allowed = Array(
            "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        var generator = SystemRandomNumberGenerator()
        return String((0..<64).map { _ in
            allowed[Int.random(in: 0..<allowed.count, using: &generator)]
        })
    }

    private static func codeChallenge(for verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func formEncode(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    /// The anchor is set on the main actor before the session starts.
    @MainActor
    private final class PresentationProvider: NSObject,
        ASWebAuthenticationPresentationContextProviding {
        var anchor: ASPresentationAnchor = ASPresentationAnchor()

        func presentationAnchor(
            for session: ASWebAuthenticationSession
        ) -> ASPresentationAnchor {
            anchor
        }
    }
}
