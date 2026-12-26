import AuthenticationServices
import Foundation

enum AuthServiceError: Error, LocalizedError {
    case invalidResponse
    case missingSupabaseKey
    case serverError(String)
    case emailConfirmationRequired
    /// The Supabase project has anonymous sign-ins turned off. Expected, not
    /// exceptional: callers fall back to unauthenticated guest mode.
    case anonymousSignInDisabled

    var errorDescription: String? {
        switch self {
        case .invalidResponse:
            return NSLocalizedString("Invalid auth response.", comment: "")
        case .missingSupabaseKey:
            return NSLocalizedString("Supabase configuration is missing.", comment: "")
        case .serverError(let message):
            return message
        case .emailConfirmationRequired:
            return NSLocalizedString("Check your email to confirm your account, then sign in.", comment: "")
        case .anonymousSignInDisabled:
            return NSLocalizedString("Anonymous sign-in is not available.", comment: "")
        }
    }
}

extension AuthServiceError {
    /// True when GoTrue rejected the refresh token or returned an auth failure (not a transport error).
    var isAuthFailure: Bool {
        guard case .serverError(let message) = self else { return false }
        let lower = message.lowercased()
        return lower.contains("invalid_grant")
            || lower.contains("invalid refresh")
            || lower.contains("refresh token")
            || lower.contains("token is expired")
            || lower.contains("invalid jwt")
    }
}

/// The slice of `AuthService` that `AppState` depends on. Injecting it keeps session
/// handling (refresh coalescing, sign-out policy) testable without a live GoTrue request.
protocol AuthClient: Sendable {
    func restoreSession() -> AuthSession?
    func clearSession()
    /// Fetches credentials without persisting them; AppState validates ownership first.
    func refreshSession(refreshToken: String) async throws -> AuthSession
    func persistRefreshedSession(_ session: AuthSession)
    func deleteAccount(accessToken: String) async throws
    func signInAnonymously() async throws -> AuthSession
    func updatePassword(accessToken: String, newPassword: String) async throws
}

extension AuthClient {
    /// Test doubles without durable storage do not need a persistence implementation.
    func persistRefreshedSession(_ session: AuthSession) {}

    /// Test doubles that never start an anonymous session behave as a project
    /// with the provider off: the app stays an unauthenticated guest.
    func signInAnonymously() async throws -> AuthSession {
        throw AuthServiceError.anonymousSignInDisabled
    }

    /// Test doubles that do not exercise password changes fail loudly.
    func updatePassword(accessToken: String, newPassword: String) async throws {
        throw AuthServiceError.invalidResponse
    }
}

extension AuthService: AuthClient {}

final class AuthService: @unchecked Sendable {
    static let shared = AuthService()

    private let keychain = KeychainStore.shared
    private let service = "com.nadavyigal.resumebuilder.auth"
    private let account = "supabase_session"

    private init() {}

    // MARK: - Session persistence

    func restoreSession() -> AuthSession? {
        guard let data = keychain.read(service: service, account: account),
              let saved = try? JSONDecoder().decode(AuthSession.self, from: data)
        else { return nil }
        let session = Self.repairingAnonymousFlag(saved)
        if session != saved {
            persist(session)
        }
        return session
    }

    /// Builds before 1.5.5 dropped `is_anonymous` on token refresh, so a guest's
    /// saved session could read as a real account. The access token saved with
    /// it still carries Supabase's `is_anonymous` claim. Trust that claim only
    /// to mark a session anonymous: a `false` or missing claim, or a token that
    /// cannot be read, leaves the session as saved, so a real account is never
    /// turned into a guest.
    ///
    /// Only a session with no saved flag is checked. Every session the old bug
    /// wrote has none, and an explicit `false` came from the server with this
    /// fix, so it wins over a token claim that may be stale.
    static func repairingAnonymousFlag(_ session: AuthSession) -> AuthSession {
        guard session.isAnonymous == nil,
              JWTDecoder.isAnonymous(from: session.accessToken) == true
        else { return session }
        return AuthSession(
            accessToken: session.accessToken,
            refreshToken: session.refreshToken,
            userId: session.userId,
            email: session.email,
            isAnonymous: true
        )
    }

    func clearSession() {
        keychain.remove(service: service, account: account)
    }

    private func persist(_ session: AuthSession) {
        if let data = try? JSONEncoder().encode(session) {
            try? keychain.save(data, service: service, account: account)
        }
    }

    // MARK: - Email sign-in

    func signInWithEmail(email: String, password: String) async throws -> AuthSession {
        let url = BackendConfig.supabaseURL
            .appendingPathComponent("auth/v1/token")
            .appending(queryItems: [URLQueryItem(name: "grant_type", value: "password")])

        let payload: [String: Any] = ["email": email, "password": password]
        let session = try await postToGoTrue(url: url, payload: payload)
        persist(session)
        return session
    }

    // MARK: - Email sign-up

    func signUpWithEmail(email: String, password: String) async throws -> AuthSession {
        let url = BackendConfig.supabaseURL.appendingPathComponent("auth/v1/signup")
        let payload: [String: Any] = ["email": email, "password": password]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(BackendConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AuthServiceError.invalidResponse
        }
        if !(200...299).contains(httpResponse.statusCode) {
            let text = String(data: data, encoding: .utf8) ?? "Sign-up failed"
            throw AuthServiceError.serverError(Self.parseGoTrueError(text))
        }

        // Supabase returns access_token=nil when email confirmation is required
        struct SignUpResponse: Decodable {
            let access_token: String?
            let refresh_token: String?
            let user: GoTrueUser?
        }
        let decoded = try JSONDecoder().decode(SignUpResponse.self, from: data)
        guard let token = decoded.access_token, let user = decoded.user else {
            throw AuthServiceError.emailConfirmationRequired
        }
        guard let refresh = decoded.refresh_token else {
            throw AuthServiceError.invalidResponse
        }

        let session = AuthSession(
            accessToken: token,
            refreshToken: refresh,
            userId: user.id,
            email: user.email,
            isAnonymous: user.is_anonymous
        )
        persist(session)
        return session
    }

    // MARK: - Password reset and change

    /// Asks Supabase to email a reset link. The email's link is set by the
    /// Supabase "Reset password" template: it opens the website's
    /// `/auth/confirm`, then `/auth/update-password`, which works on any device.
    /// Supabase answers 200 for an unknown address too, so this never reveals
    /// whether an account exists.
    func sendPasswordReset(email: String) async throws {
        let request = try Self.makeRecoverRequest(email: email)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AuthServiceError.invalidResponse
        }
        if !(200...299).contains(httpResponse.statusCode) {
            let text = String(data: data, encoding: .utf8) ?? "Could not send the reset email"
            throw AuthServiceError.serverError(Self.parseGoTrueError(text))
        }
    }

    /// Sets a new password for the signed-in account. A 401 is thrown as
    /// `APIClientError.unauthorized` so `AppState.callWithFreshToken` retries
    /// once with a refreshed token.
    func updatePassword(accessToken: String, newPassword: String) async throws {
        let request = try Self.makeUpdatePasswordRequest(accessToken: accessToken, newPassword: newPassword)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AuthServiceError.invalidResponse
        }
        if Self.isExpiredSession(statusCode: httpResponse.statusCode, body: data) {
            throw APIClientError.unauthorized
        }
        if !(200...299).contains(httpResponse.statusCode) {
            let text = String(data: data, encoding: .utf8) ?? "Could not change the password"
            throw AuthServiceError.serverError(Self.parseGoTrueError(text))
        }
    }

    /// GoTrue answers an expired or invalid access token with 401, or with 403
    /// and `error_code: "bad_jwt"`. Other 403s (for example a reauthentication
    /// requirement) stay server errors with their own message.
    static func isExpiredSession(statusCode: Int, body: Data) -> Bool {
        if statusCode == 401 { return true }
        guard statusCode == 403,
              let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        else { return false }
        return json["error_code"] as? String == "bad_jwt"
    }

    static func makeRecoverRequest(email: String) throws -> URLRequest {
        let url = BackendConfig.supabaseURL.appendingPathComponent("auth/v1/recover")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(BackendConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["email": email])
        request.timeoutInterval = 20
        return request
    }

    static func makeUpdatePasswordRequest(accessToken: String, newPassword: String) throws -> URLRequest {
        let url = BackendConfig.supabaseURL.appendingPathComponent("auth/v1/user")
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(BackendConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["password": newPassword])
        request.timeoutInterval = 20
        return request
    }

    // MARK: - Anonymous sign-in

    /// Creates a Supabase anonymous session: a real `auth.users` row with a real
    /// `auth.uid()` and the `authenticated` role, carrying `is_anonymous: true`.
    ///
    /// This is what lets a guest reach endpoints that call `supabase.auth.getUser()`
    /// and tables whose RLS is `auth.uid() = user_id`, without any endpoint or
    /// policy changes. Signing in to a real account returns a different
    /// `user_id`; `AppState.setSession` has the server move the guest's work.
    ///
    /// GoTrue exposes this as `POST /auth/v1/signup` with an empty body — the
    /// same endpoint as email sign-up, distinguished only by sending no
    /// credentials. Throws `.anonymousSignInDisabled` when the project has the
    /// provider turned off, so callers can fall back to unauthenticated guest
    /// mode rather than failing the launch.
    func signInAnonymously() async throws -> AuthSession {
        let url = BackendConfig.supabaseURL.appendingPathComponent("auth/v1/signup")

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(BackendConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.httpBody = try JSONSerialization.data(withJSONObject: [String: Any]())
        // Bounded well below URLSession's 60s default. Nothing user-visible waits
        // on this, but an unbounded request would keep a launch-time task alive
        // for a minute on a bad network for no benefit; the next launch retries.
        request.timeoutInterval = 10

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AuthServiceError.invalidResponse
        }

        if !(200...299).contains(httpResponse.statusCode) {
            let text = String(data: data, encoding: .utf8) ?? "Anonymous sign-in failed"
            if Self.indicatesAnonymousDisabled(text) {
                throw AuthServiceError.anonymousSignInDisabled
            }
            throw AuthServiceError.serverError(Self.parseGoTrueError(text))
        }

        struct AnonymousResponse: Decodable {
            let access_token: String?
            let refresh_token: String?
            let user: AnonymousUser?

            struct AnonymousUser: Decodable {
                let id: String
                let email: String?
                let is_anonymous: Bool?
            }
        }

        let decoded = try JSONDecoder().decode(AnonymousResponse.self, from: data)
        guard let token = decoded.access_token,
              let refresh = decoded.refresh_token,
              let user = decoded.user else {
            // A 200 with no tokens is what confirmation-required sign-up returns.
            // An anonymous sign-in can never legitimately land here, so treat it
            // as the provider being unavailable rather than persisting a
            // half-session that every later call would 401 on.
            throw AuthServiceError.anonymousSignInDisabled
        }

        let session = AuthSession(
            accessToken: token,
            refreshToken: refresh,
            userId: user.id,
            email: user.email,
            // Trust the server's flag, but default to true: this method only
            // ever creates anonymous sessions, and mislabelling one as a real
            // account would wrongly show a guest the signed-in UI.
            isAnonymous: user.is_anonymous ?? true
        )
        persist(session)
        return session
    }

    /// GoTrue reports a disabled anonymous provider inconsistently across
    /// versions — sometimes `anonymous_provider_disabled`, sometimes a generic
    /// signup-disabled message — so match on either.
    private static func indicatesAnonymousDisabled(_ raw: String) -> Bool {
        let lower = raw.lowercased()
        return lower.contains("anonymous_provider_disabled")
            || lower.contains("anonymous sign-ins are disabled")
            || lower.contains("signups not allowed")
            || lower.contains("signup_disabled")
    }

    // MARK: - Sign in with Apple

    @MainActor
    func signInWithApple() async throws -> AuthSession {
        let (credential, rawNonce) = try await SignInWithAppleCoordinator.signIn()

        guard let tokenData = credential.identityToken,
              let idToken = String(data: tokenData, encoding: .utf8) else {
            throw AuthServiceError.invalidResponse
        }

        let url = BackendConfig.supabaseURL
            .appendingPathComponent("auth/v1/token")
            .appending(queryItems: [URLQueryItem(name: "grant_type", value: "id_token")])

        let payload: [String: Any] = [
            "provider": "apple",
            "id_token": idToken,
            "nonce": rawNonce,
        ]
        let session = try await postToGoTrue(url: url, payload: payload)
        persist(session)
        return session
    }

    // MARK: - Account deletion

    /// Permanently deletes the user's account and all server-side data via the
    /// `delete_account` edge function (App Store Guideline 5.1.1(v)).
    func deleteAccount(accessToken: String) async throws {
        let url = BackendConfig.supabaseURL.appendingPathComponent("functions/v1/delete_account")

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(BackendConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = Data("{}".utf8)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AuthServiceError.invalidResponse
        }

        struct DeleteAccountResponse: Decodable {
            let success: Bool?
            let error: String?
        }
        let decoded = try? JSONDecoder().decode(DeleteAccountResponse.self, from: data)

        guard (200...299).contains(httpResponse.statusCode), decoded?.success == true else {
            throw AuthServiceError.serverError(decoded?.error ?? "Account deletion failed. Please try again.")
        }

        clearSession()
    }

    // MARK: - Token refresh

    func refreshSession(refreshToken: String) async throws -> AuthSession {
        let url = BackendConfig.supabaseURL
            .appendingPathComponent("auth/v1/token")
            .appending(queryItems: [URLQueryItem(name: "grant_type", value: "refresh_token")])

        let payload: [String: Any] = ["refresh_token": refreshToken]
        return try await postToGoTrue(url: url, payload: payload)
    }

    func persistRefreshedSession(_ session: AuthSession) {
        persist(session)
    }

    // MARK: - Shared GoTrue POST helper

    private func postToGoTrue(url: URL, payload: [String: Any]) async throws -> AuthSession {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(BackendConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw AuthServiceError.invalidResponse
        }
        if !(200...299).contains(httpResponse.statusCode) {
            let text = String(data: data, encoding: .utf8) ?? "Authentication failed"
            throw AuthServiceError.serverError(Self.parseGoTrueError(text))
        }

        return try JSONDecoder().decode(GoTrueResponse.self, from: data).makeSession()
    }

    // GoTrue includes numeric codes and nested details alongside its message.
    static func parseGoTrueError(_ raw: String) -> String {
        guard let data = raw.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return raw }
        for key in ["msg", "message", "error_description", "error"] {
            if let message = json[key] as? String,
               !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return message
            }
        }
        return raw
    }
}

// MARK: - Shared GoTrue response shapes

nonisolated struct GoTrueUser: Decodable, Sendable {
    let id: String
    let email: String?
    /// GoTrue sends this on every user object. Optional because older GoTrue
    /// versions omit it; absent means a real account, matching `AuthSession`.
    let is_anonymous: Bool?
}

/// GoTrue token payload. A response with no `refresh_token` cannot be persisted as a
/// session — the app would be unable to refresh — so it is rejected as `.invalidResponse`.
nonisolated struct GoTrueResponse: Decodable, Sendable {
    let access_token: String
    let refresh_token: String?
    let user: GoTrueUser

    @MainActor
    func makeSession() throws -> AuthSession {
        guard let refresh = refresh_token else {
            throw AuthServiceError.invalidResponse
        }
        return AuthSession(
            accessToken: access_token,
            refreshToken: refresh,
            userId: user.id,
            email: user.email,
            // Refresh, email and Apple sign-in all land here. Dropping the flag
            // made the first token refresh save an anonymous guest as a real
            // account, which showed them the signed-in UI.
            isAnonymous: user.is_anonymous
        )
    }
}
