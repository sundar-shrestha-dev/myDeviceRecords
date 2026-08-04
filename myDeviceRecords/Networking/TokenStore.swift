//
//  TokenStore.swift
//  myDeviceRecords
//
//  Credentials live in the Keychain, not UserDefaults. UserDefaults is a
//  plist in the app container — readable from a backup or a jailbroken
//  device — and a refresh token is a 30-day credential.
//

import Foundation
import Security

struct StoredSession: Codable, Equatable {
    var accessToken: String
    var refreshToken: String
    /// When the access token stops being accepted.
    var accessExpiresAt: Date
    var username: String
    var role: UserRole

    /// Treated as expired slightly early so a request doesn't die in flight.
    var isAccessExpired: Bool {
        Date() >= accessExpiresAt.addingTimeInterval(-30)
    }
}

enum UserRole: String, Codable, CaseIterable, Hashable {
    case admin
    case user

    var displayName: String { self == .admin ? "Administrator" : "Standard User" }
    var symbol: String { self == .admin ? "key.fill" : "person.fill" }
    var isAdmin: Bool { self == .admin }
}

/// Keychain-backed session storage.
enum TokenStore {
    private static let service = "com.onekube.myDeviceRecords.session"
    private static let account = "current"

    static func save(_ session: StoredSession) {
        guard let data = try? JSONEncoder().encode(session) else { return }

        // Delete-then-add rather than SecItemUpdate: fewer states to get wrong.
        SecItemDelete(baseQuery() as CFDictionary)

        var attributes = baseQuery()
        attributes[kSecValueData as String] = data
        // Never synced to iCloud, and unreadable while the device is locked.
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func load() -> StoredSession? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }

        return try? JSONDecoder().decode(StoredSession.self, from: data)
    }

    static func clear() {
        SecItemDelete(baseQuery() as CFDictionary)
    }

    private static func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}
