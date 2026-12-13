import Foundation
import Observation
import AuthenticationServices
import CryptoKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Cognito OIDC login for the native app, using the authorization-code flow
/// with PKCE presented in an ASWebAuthenticationSession (mirrors the Angular
/// oidc-client-ts AuthService).
///
/// NOTE: register `library://auth/callback` as an allowed callback URL (and
/// sign-out URL) on the Cognito app client `hth0eint9eg1h7b01jqp4ng55`.
@Observable
@MainActor
final class AuthService {
    struct StoredUser: Codable {
        var idToken: String
        var accessToken: String
        var refreshToken: String?
        var expiresAt: Date
    }

    private struct Discovery: Decodable {
        let issuer: String
        let authorization_endpoint: String
        let token_endpoint: String
        let end_session_endpoint: String?
    }

    private struct TokenResponse: Decodable {
        let access_token: String
        let id_token: String?
        let refresh_token: String?
        let expires_in: Int
        let token_type: String
    }

    // Cognito serves the OIDC discovery document from the issuer endpoint,
    // NOT from the user pool hosted-login domain.
    static let issuer = "https://cognito-idp.eusc-de-east-1.amazonaws.eu/eusc-de-east-1_XK6lqqW9C"
    static let clientId = "hth0eint9eg1h7b01jqp4ng55"
    static let hostedDomain = "https://eusc-de-east-1xk6lqqw9c.auth.cognito-idp.eusc-de-east-1.on.amazonwebservices.eu"
    static let redirectURI = "library://auth/callback"
    static let scope = "openid email profile"
    static let callbackScheme = "library"

    private enum StoreKeys {
        static let user = "library.oidc.user"
    }

    enum AuthError: Error, LocalizedError {
        case discoveryFailed
        case tokenExchangeFailed(String)
        case invalidCallback
        var errorDescription: String? {
            switch self {
            case .discoveryFailed: return "Could not load the OIDC discovery document."
            case .tokenExchangeFailed(let m): return "Token exchange failed: \(m)"
            case .invalidCallback: return "Invalid sign-in callback."
            }
        }
    }

    var user: StoredUser?
    var isAuthenticated = false
    var authChecked = false   // true once the initial session check has run
    var editMode = false
    var lastError: String?

    private var discovery: Discovery?
    private var pendingVerifier: String?
    private var pendingState: String?

    init() {
        user = Self.loadUser()
        isAuthenticated = user != nil
    }

    // MARK: - Persistence (UserDefaults; sufficient for a single-user personal app)

    private static func loadUser() -> StoredUser? {
        guard let data = UserDefaults.standard.data(forKey: StoreKeys.user) else { return nil }
        return try? JSONDecoder().decode(StoredUser.self, from: data)
    }

    private func saveUser() {
        if let user {
            let data = try? JSONEncoder().encode(user)
            UserDefaults.standard.set(data, forKey: StoreKeys.user)
        } else {
            UserDefaults.standard.removeObject(forKey: StoreKeys.user)
        }
    }

    // MARK: - Session state

    /// A stored user whose tokens have expired is not a valid session; renew
    /// silently with the refresh token. Returns false if the user must log in again.
    func ensureFreshUser() async -> Bool {
        guard var u = user else { return false }
        if u.expiresAt.timeIntervalSinceNow < 60 {
            do {
                u = try await refresh(user: u)
                user = u
                saveUser()
            } catch {
                print("[auth] session renewal failed:", error)
                user = nil
                saveUser()
                return false
            }
        }
        isAuthenticated = true
        return true
    }

    /// The EUSC API Gateway Cognito authorizer validates the `aud` claim, which
    /// only ID tokens carry, so API requests present the ID token as the bearer.
    func bearerToken() async -> String? {
        return user?.idToken
    }

    // MARK: - Login / logout

    func login() async {
        lastError = nil
        do {
            let doc = try await getDiscovery()
            let verifier = Self.makeCodeVerifier()
            let state = UUID().uuidString
            pendingVerifier = verifier
            pendingState = state
            var comps = URLComponents(string: doc.authorization_endpoint)!
            comps.queryItems = [
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "client_id", value: Self.clientId),
                URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
                URLQueryItem(name: "scope", value: Self.scope),
                URLQueryItem(name: "code_challenge", value: Self.codeChallenge(for: verifier)),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
                URLQueryItem(name: "state", value: state),
                URLQueryItem(name: "nonce", value: UUID().uuidString),
            ]
            guard let url = comps.url else { return }
            if let callback = await runAuthSession(url: url) {
                await handleCallback(callback)
            }
        } catch {
            lastError = error.localizedDescription
            print("[auth] login error:", error)
        }
    }

    /// Entry point for the `library://` callback URL (wired to .onOpenURL).
    func handleCallbackURL(_ url: URL) async {
        guard url.scheme == Self.callbackScheme else { return }
        await handleCallback(url)
    }

    private func handleCallback(_ url: URL) async {
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = comps?.queryItems ?? []
        if let error = items.first(where: { $0.name == "error" })?.value {
            lastError = "Sign-in failed: \(error)"
            print("[auth] callback error:", error)
            return
        }
        guard let code = items.first(where: { $0.name == "code" })?.value,
              let state = items.first(where: { $0.name == "state" })?.value,
              state == pendingState,
              let verifier = pendingVerifier
        else {
            lastError = AuthError.invalidCallback.localizedDescription
            return
        }
        do {
            let tokens = try await exchangeCode(code, verifier: verifier)
            user = StoredUser(
                idToken: tokens.id_token ?? tokens.access_token,
                accessToken: tokens.access_token,
                refreshToken: tokens.refresh_token,
                expiresAt: Date().addingTimeInterval(TimeInterval(tokens.expires_in))
            )
            saveUser()
            isAuthenticated = true
            pendingVerifier = nil
            pendingState = nil
        } catch {
            lastError = error.localizedDescription
            print("[auth] token exchange failed:", error)
        }
    }

    func logout() async {
        // Clear the local session first, then end the Cognito session.
        user = nil
        isAuthenticated = false
        saveUser()
        var comps = URLComponents(string: Self.hostedDomain + "/logout")!
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: Self.clientId),
            URLQueryItem(name: "logout_uri", value: Self.redirectURI),
        ]
        if let url = comps.url {
            _ = await runAuthSession(url: url)
        }
    }

    // MARK: - Edit mode

    func toggleEditing() {
        editMode.toggle()
    }

    func getIsEditing() -> Bool {
        editMode
    }

    // MARK: - OIDC plumbing

    private func getDiscovery() async throws -> Discovery {
        if let discovery { return discovery }
        guard let url = URL(string: Self.issuer + "/.well-known/openid-configuration") else {
            throw AuthError.discoveryFailed
        }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw AuthError.discoveryFailed
        }
        let doc = try JSONDecoder().decode(Discovery.self, from: data)
        discovery = doc
        return doc
    }

    private func exchangeCode(_ code: String, verifier: String) async throws -> TokenResponse {
        let doc = try await getDiscovery()
        return try await postTokenRequest(doc.token_endpoint, items: [
            ("grant_type", "authorization_code"),
            ("client_id", Self.clientId),
            ("code", code),
            ("redirect_uri", Self.redirectURI),
            ("code_verifier", verifier),
        ])
    }

    private func refresh(user u: StoredUser) async throws -> StoredUser {
        guard let refreshToken = u.refreshToken else { throw AuthError.tokenExchangeFailed("no refresh token") }
        let doc = try await getDiscovery()
        let tokens = try await postTokenRequest(doc.token_endpoint, items: [
            ("grant_type", "refresh_token"),
            ("client_id", Self.clientId),
            ("refresh_token", refreshToken),
        ])
        return StoredUser(
            idToken: tokens.id_token ?? u.idToken,
            accessToken: tokens.access_token,
            refreshToken: tokens.refresh_token ?? refreshToken,
            expiresAt: Date().addingTimeInterval(TimeInterval(tokens.expires_in))
        )
    }

    private func postTokenRequest(_ endpoint: String, items: [(String, String)]) async throws -> TokenResponse {
        var comps = URLComponents()
        comps.queryItems = items.map { URLQueryItem(name: $0.0, value: $0.1) }
        var req = URLRequest(url: URL(string: endpoint)!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = comps.percentEncodedQuery?.data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw AuthError.tokenExchangeFailed("HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0): \(body)")
        }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }

    private func runAuthSession(url: URL) async -> URL? {
        await withCheckedContinuation { continuation in
            // The completion handler is delivered on AuthenticationServices' XPC
            // reply queue, NOT the main thread. With MainActor default isolation
            // an inferred @MainActor closure crashes with _dispatch_assert_queue_fail,
            // so build it in a nonisolated context.
            let session = ASWebAuthenticationSession(
                url: url,
                callbackURLScheme: Self.callbackScheme,
                completionHandler: Self.authCompletion(continuation)
            )
            session.presentationContextProvider = PresentationContextProvider.shared
            session.prefersEphemeralWebBrowserSession = false
            session.start()
        }
    }

    /// Builds the session completion closure in a nonisolated context.
    /// `CheckedContinuation.resume` is thread-safe, so this is safe on any queue.
    private nonisolated static func authCompletion(
        _ continuation: CheckedContinuation<URL?, Never>
    ) -> (URL?, Error?) -> Void {
        { callbackURL, error in
            continuation.resume(returning: error == nil ? callbackURL : nil)
        }
    }

    // MARK: - PKCE helpers

    private static func makeCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URLEncodedString()
    }

    private static func codeChallenge(for verifier: String) -> String {
        let hash = SHA256.hash(data: Data(verifier.utf8))
        return Data(hash).base64URLEncodedString()
    }
}

extension Data {
    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

private final class PresentationContextProvider: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = PresentationContextProvider()

    // Called by the framework when presenting the sheet; not main-actor isolated
    // so it can be invoked from any queue without tripping dispatch assertions.
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        #if os(macOS)
        return MainActor.assumeIsolated { NSApp.keyWindow ?? NSWindow() }
        #else
        return MainActor.assumeIsolated {
            guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first else {
                fatalError("No UIWindowScene available for web auth presentation")
            }
            return scene.keyWindow ?? UIWindow(windowScene: scene)
        }
        #endif
    }
}
