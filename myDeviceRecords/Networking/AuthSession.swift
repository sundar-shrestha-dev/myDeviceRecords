//
//  AuthSession.swift
//  myDeviceRecords
//
//  Owns the signed-in session and the access-token lifecycle.
//

import Foundation

/// Serializes access to the stored session and guarantees that a burst of
/// concurrent requests triggers at most one token refresh.
actor AuthSession {
    static let shared = AuthSession()

    private var session: StoredSession?
    private var refreshTask: Task<StoredSession, Error>?

    private init() {
        session = TokenStore.load()
    }

    // MARK: - State

    var current: StoredSession? { session }
    var isSignedIn: Bool { session != nil }

    func adopt(_ new: StoredSession) {
        session = new
        TokenStore.save(new)
    }

    func clear() {
        session = nil
        refreshTask = nil
        TokenStore.clear()
    }

    // MARK: - Access tokens

    /// A usable access token, refreshing first if the current one has expired.
    /// Returns nil when nobody is signed in.
    func validAccessToken() async throws -> String? {
        guard let session else { return nil }
        guard session.isAccessExpired else { return session.accessToken }
        return try await refreshedSession().accessToken
    }

    /// Force a refresh — used after a 401 on a token we believed was valid.
    func forceRefresh() async throws -> String {
        try await refreshedSession().accessToken
    }

    /// Single-flight: concurrent callers await the same in-progress refresh
    /// instead of each spending the one-use refresh token and tripping the
    /// server's reuse detection, which would revoke every session.
    private func refreshedSession() async throws -> StoredSession {
        if let refreshTask {
            return try await refreshTask.value
        }

        guard let existing = session else {
            throw APIError.unauthorized
        }

        let task = Task<StoredSession, Error> {
            let renewed = try await AuthAPI.refresh(refreshToken: existing.refreshToken)
            return StoredSession(
                accessToken: renewed.accessToken,
                refreshToken: renewed.refreshToken,
                accessExpiresAt: Date().addingTimeInterval(TimeInterval(renewed.expiresIn)),
                username: existing.username,
                role: existing.role
            )
        }
        refreshTask = task

        do {
            let renewed = try await task.value
            refreshTask = nil
            adopt(renewed)
            return renewed
        } catch {
            refreshTask = nil
            // The refresh token is spent or revoked — the session is over.
            clear()
            throw error
        }
    }
}
