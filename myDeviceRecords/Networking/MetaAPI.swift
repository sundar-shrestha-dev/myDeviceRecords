//
//  MetaAPI.swift
//  myDeviceRecords
//
//  What the API deploy is, and its release notes.
//

import Foundation

nonisolated struct APIVersionInfo: Decodable, Sendable {
    let service: String
    let version: String
    let commit: String
    let branch: String
    let startedAt: Date

    enum CodingKeys: String, CodingKey {
        case service, version, commit, branch
        case startedAt = "started_at"
    }

    /// `1.2.0 (3f2a9c1)`, or the bare version when the host didn't say.
    var label: String { commit.isEmpty ? version : "\(version) (\(commit.prefix(7)))" }
}

/// An app build that has called the API since it last started.
nonisolated struct ClientSighting: Decodable, Hashable, Sendable, Identifiable {
    let platform: String
    let version: String
    let lastSeen: Date

    enum CodingKeys: String, CodingKey {
        case platform, version
        case lastSeen = "last_seen"
    }

    var id: String { "\(platform)/\(version)" }

    var platformName: String {
        switch platform {
        case "ios": "iOS"
        case "macos": "macOS"
        case "web": "Web"
        default: platform
        }
    }
}

nonisolated struct APIReleases: Decodable, Sendable {
    let api: APIVersionInfo
    let clients: [ClientSighting]
    let releases: [ReleaseNote]
}

enum MetaAPI {
    private static var client: APIClient { .shared }

    static func version() async throws -> APIVersionInfo {
        try await client.get("/v1/version")
    }

    /// Admin only.
    static func releases() async throws -> APIReleases {
        try await client.get("/v1/releases")
    }
}
