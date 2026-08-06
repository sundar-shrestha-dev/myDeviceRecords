//
//  AuthAPI.swift
//  myDeviceRecords
//

import Foundation

// MARK: - Wire types

nonisolated struct AccountProfile: Codable, Identifiable, Hashable {
    let id: UUID
    let username: String
    let fullName: String
    let role: UserRole
    let isActive: Bool
    let mustChangePassword: Bool
    let lastLoginAt: Date?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, username, role
        case fullName = "full_name"
        case isActive = "is_active"
        case mustChangePassword = "must_change_password"
        case lastLoginAt = "last_login_at"
        case createdAt = "created_at"
    }

    var displayName: String { fullName.isEmpty ? username : fullName }
}

nonisolated struct TokenPairResponse: Decodable {
    let accessToken: String
    let refreshToken: String
    let expiresIn: Int
    let user: AccountProfile

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
        case user
    }
}

nonisolated struct RefreshResponse: Decodable {
    let accessToken: String
    let refreshToken: String
    let expiresIn: Int

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
    }
}

nonisolated struct ActivityEntry: Decodable, Identifiable, Hashable {
    let id: Int
    let username: String
    let event: String
    let succeeded: Bool
    let ipAddress: String
    let detail: String
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, username, event, succeeded, detail
        case ipAddress = "ip_address"
        case createdAt = "created_at"
    }

    var title: String {
        switch event {
        case "login_success": "Signed in"
        case "login_failed": "Failed sign-in"
        case "logout": "Signed out"
        case "token_refresh": "Session renewed"
        case "password_changed": "Password changed"
        case "account_locked": "Account locked"
        case "user_created": "User created"
        case "user_updated": "User updated"
        case "user_deleted": "User deleted"
        default: event
        }
    }

    var symbol: String {
        switch event {
        case "login_success": "checkmark.circle.fill"
        case "login_failed": "xmark.circle.fill"
        case "logout": "arrow.right.square"
        case "token_refresh": "arrow.triangle.2.circlepath"
        case "password_changed": "key.fill"
        case "account_locked": "lock.fill"
        default: "person.crop.circle"
        }
    }
}

// MARK: - Endpoints

enum AuthAPI {
    private static var client: APIClient { .shared }

    static func login(username: String, password: String) async throws -> TokenPairResponse {
        try await client.post(
            "/v1/auth/login",
            json: ["username": username, "password": password],
            authenticated: false
        )
    }

    /// Called only by `AuthSession`, which serializes it — a refresh token is
    /// single-use and concurrent calls would trip the server's reuse detection.
    static func refresh(refreshToken: String) async throws -> RefreshResponse {
        try await client.post(
            "/v1/auth/refresh",
            json: ["refresh_token": refreshToken],
            authenticated: false
        )
    }

    static func logout(refreshToken: String) async throws {
        try await client.send("/v1/auth/logout", method: "POST", json: ["refresh_token": refreshToken])
    }

    static func me() async throws -> AccountProfile {
        try await client.get("/v1/auth/me")
    }

    static func changePassword(current: String, new: String) async throws {
        try await client.send(
            "/v1/auth/change-password",
            method: "POST",
            json: ["current_password": current, "new_password": new]
        )
    }

    static func myActivity(limit: Int = 30) async throws -> [ActivityEntry] {
        try await client.get("/v1/auth/my-activity", query: [.init(name: "limit", value: String(limit))])
    }

    // MARK: Admin

    static func listUsers() async throws -> [AccountProfile] {
        try await client.get("/v1/users")
    }

    static func createUser(
        username: String,
        password: String,
        fullName: String,
        role: UserRole,
        mustChangePassword: Bool
    ) async throws -> AccountProfile {
        try await client.post(
            "/v1/users",
            json: [
                "username": username,
                "password": password,
                "full_name": fullName,
                "role": role.rawValue,
                "must_change_password": mustChangePassword,
            ]
        )
    }

    static func updateUser(
        _ user: AccountProfile,
        role: UserRole? = nil,
        isActive: Bool? = nil,
        fullName: String? = nil
    ) async throws -> AccountProfile {
        var body: [String: Any] = [:]
        if let role { body["role"] = role.rawValue }
        if let isActive { body["is_active"] = isActive }
        if let fullName { body["full_name"] = fullName }
        return try await client.patch("/v1/users/\(user.id.uuidString)", json: body)
    }

    static func resetPassword(_ user: AccountProfile, newPassword: String) async throws {
        try await client.send(
            "/v1/users/\(user.id.uuidString)/password",
            method: "POST",
            json: ["new_password": newPassword, "must_change_password": true]
        )
    }

    static func unlock(_ user: AccountProfile) async throws {
        try await client.send("/v1/users/\(user.id.uuidString)/unlock", method: "POST")
    }

    static func deleteUser(_ user: AccountProfile) async throws {
        try await client.delete("/v1/users/\(user.id.uuidString)")
    }

    static func activity(limit: Int = 100, onlyFailures: Bool = false) async throws -> [ActivityEntry] {
        try await client.get(
            "/v1/users/activity",
            query: [
                .init(name: "limit", value: String(limit)),
                .init(name: "only_failures", value: onlyFailures ? "true" : "false"),
            ]
        )
    }
}
