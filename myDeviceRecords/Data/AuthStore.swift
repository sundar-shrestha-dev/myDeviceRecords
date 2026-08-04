//
//  AuthStore.swift
//  myDeviceRecords
//
//  Observable wrapper over AuthSession that the views bind to.
//

import Observation
import SwiftUI

@MainActor
@Observable
final class AuthStore {

    enum Phase: Equatable {
        /// Checking the Keychain for an existing session.
        case restoring
        case signedOut
        case signedIn
        /// Authenticated, but the server requires a password change first.
        case mustChangePassword
    }

    private(set) var phase: Phase = .restoring
    private(set) var account: AccountProfile?
    private(set) var isWorking = false
    var errorMessage: String?

    var isAdmin: Bool { account?.role.isAdmin ?? false }
    var username: String { account?.username ?? "" }

    // MARK: - Startup

    /// Restore a Keychain session and confirm it's still good.
    func restore() async {
        guard await AuthSession.shared.isSignedIn else {
            phase = .signedOut
            return
        }

        do {
            // /auth/me both validates the token and re-reads the role, so a
            // demotion or deactivation takes effect on next launch.
            let profile = try await AuthAPI.me()
            adopt(profile)
        } catch let error as APIError where error.isConnectivityProblem {
            // Offline at launch: trust the stored session rather than locking
            // the user out of cached inventory they can legitimately read.
            if let stored = await AuthSession.shared.current {
                account = AccountProfile(
                    id: UUID(), username: stored.username, fullName: "",
                    role: stored.role, isActive: true, mustChangePassword: false,
                    lastLoginAt: nil, createdAt: Date()
                )
                phase = .signedIn
            } else {
                phase = .signedOut
            }
        } catch {
            await AuthSession.shared.clear()
            phase = .signedOut
        }
    }

    // MARK: - Sign in / out

    func signIn(username: String, password: String) async -> Bool {
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }

        do {
            let pair = try await AuthAPI.login(username: username, password: password)
            await AuthSession.shared.adopt(
                StoredSession(
                    accessToken: pair.accessToken,
                    refreshToken: pair.refreshToken,
                    accessExpiresAt: Date().addingTimeInterval(TimeInterval(pair.expiresIn)),
                    username: pair.user.username,
                    role: pair.user.role
                )
            )
            adopt(pair.user)
            return true
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
            return false
        }
    }

    func signOut() async {
        isWorking = true
        defer { isWorking = false }

        // Best-effort server-side revocation; the local session goes either way.
        if let stored = await AuthSession.shared.current {
            try? await AuthAPI.logout(refreshToken: stored.refreshToken)
        }
        await AuthSession.shared.clear()
        account = nil
        errorMessage = nil
        phase = .signedOut
    }

    /// Called when a request comes back signed-out mid-session.
    func handleSessionExpired() async {
        await AuthSession.shared.clear()
        account = nil
        phase = .signedOut
        errorMessage = "Your session has ended. Please sign in again."
    }

    // MARK: - Password

    func changePassword(current: String, new: String) async -> Bool {
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }

        do {
            try await AuthAPI.changePassword(current: current, new: new)
            // The server revoked every other session; ours stays valid until
            // the access token expires. Re-read the profile to clear the flag.
            if let profile = try? await AuthAPI.me() { adopt(profile) } else { phase = .signedIn }
            return true
        } catch {
            errorMessage = (error as? APIError)?.errorDescription ?? error.localizedDescription
            return false
        }
    }

    private func adopt(_ profile: AccountProfile) {
        account = profile
        phase = profile.mustChangePassword ? .mustChangePassword : .signedIn
    }
}
