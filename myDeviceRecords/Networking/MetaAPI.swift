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
    /// Nil when the API is older than 1.2.0 and could only report its version.
    let startedAt: Date?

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

    /// The root of every API version, which has always named its version.
    private nonisolated struct RootInfo: Decodable {
        let service: String?
        let version: String
        let commit: String?
    }

    /// The API's version. One older than 1.2.0 has no /v1/version but names
    /// its version at `/`, so an app shipped ahead of its API still says which
    /// API it is talking to.
    static func version() async throws -> APIVersionInfo {
        do {
            return try await client.get("/v1/version")
        } catch APIError.notFound {
            let root: RootInfo = try await client.get("/", authenticated: false)
            return APIVersionInfo(
                service: root.service ?? "iRecord API",
                version: root.version,
                commit: root.commit ?? "",
                branch: "",
                startedAt: nil
            )
        }
    }

    /// Admin only.
    static func releases() async throws -> APIReleases {
        try await client.get("/v1/releases")
    }
}
