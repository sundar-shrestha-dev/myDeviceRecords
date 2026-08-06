//
//  InventoryAPI.swift
//  myDeviceRecords
//
//  Endpoint wrappers. Everything the app needs from /v1, in one place.
//
//  The app loads the whole inventory and derives issues, duplicates, claim
//  groups and availability locally (see InventoryIndex), so the endpoints that
//  only re-derive those server-side are deliberately not wrapped here. What
//  remains is what genuinely has to happen on the server.
//

import Foundation

// MARK: - Wire responses

/// Paged list envelope from `GET /v1/devices`.
nonisolated struct DevicePage: Decodable {
    let items: [Device]
    let total: Int
    let limit: Int
    let offset: Int
}

/// `GET /v1/stats/overview` — used to cross-check the locally computed
/// dashboard figures and to show server totals before the full list arrives.
nonisolated struct ServerOverview: Decodable {
    let total: Int
    let active: Int
    let available: Int
    let claimed: Int
    let installed: Int
    let blacklisted: Int
    let locked: Int
    let used: Int
    let flagged: Int
    let deploymentRate: Double
    let healthScore: Int

    // Fleet composition. Non-Apple units carry a line and a holder, which the
    // Apple sheet never recorded, so those get their own headline numbers.
    let apple: Int
    let nonApple: Int
    let assigned: Int
    let withLine: Int

    // Reward pipeline. `free` is the headline number: what is left to claim.
    let free: Int
    let reserved: Int
    let rewardClaimed: Int
    let ineligible: Int

    enum CodingKeys: String, CodingKey {
        case total, active, available, claimed, installed, blacklisted, locked, used, flagged
        case apple, assigned, free, reserved, ineligible
        case deploymentRate = "deployment_rate"
        case healthScore = "health_score"
        case nonApple = "non_apple"
        case withLine = "with_line"
        case rewardClaimed = "reward_claimed"
    }
}

/// `POST /v1/devices/reward` — the result of moving a set of units through the
/// claim process in one transaction.
nonisolated struct RewardResult: Decodable {
    let updated: Int
    let rewardState: RewardState
    let claimedBy: String
    let items: [Device]

    enum CodingKeys: String, CodingKey {
        case updated, items
        case rewardState = "reward_state"
        case claimedBy = "claimed_by"
    }
}

nonisolated struct ServerHealth: Decodable {
    let status: String
    let database: String
}

// MARK: - API

enum InventoryAPI {
    private static var client: APIClient { .shared }

    /// Every device. The API caps `limit` at 500, so pages are walked until
    /// the reported total is covered — the inventory is small, and a partial
    /// list would silently corrupt every dashboard aggregate.
    static func fetchAllDevices() async throws -> [Device] {
        var collected: [Device] = []
        var offset = 0
        let pageSize = 500

        while true {
            let page: DevicePage = try await client.get(
                "/v1/devices",
                query: [
                    URLQueryItem(name: "limit", value: String(pageSize)),
                    URLQueryItem(name: "offset", value: String(offset)),
                    URLQueryItem(name: "sort", value: "newest"),
                ]
            )
            collected.append(contentsOf: page.items)

            offset += pageSize
            if collected.count >= page.total || page.items.isEmpty { break }
        }

        return collected
    }

    static func create(_ device: Device) async throws -> Device {
        try await client.post("/v1/devices", json: device.writePayload)
    }

    static func update(_ device: Device) async throws -> Device {
        try await client.patch("/v1/devices/\(device.id.uuidString)", json: device.writePayload)
    }

    static func setStatus(_ status: DeviceStatus, for device: Device) async throws -> Device {
        try await client.post(
            "/v1/devices/\(device.id.uuidString)/status",
            json: ["status": status.rawValue]
        )
    }

    static func delete(_ device: Device) async throws {
        try await client.delete("/v1/devices/\(device.id.uuidString)")
    }

    // MARK: Reward claims

    /// Reserve, claim, or release a set of units in one transaction.
    ///
    /// A reward claim normally consumes four units at once, so this takes a set
    /// rather than issuing four calls and hoping all four land. This one has to
    /// be a server call rather than a local edit: it is the only operation that
    /// needs all four units to move or none of them to.
    ///
    /// The server refuses outright — 409 — if any unit in the set is
    /// blacklisted or non-US, which is the mistake the availability split
    /// exists to prevent. Releasing to `.free` clears the attribution
    /// server-side; a unit that is free but still carries someone's name would
    /// keep showing up in their claim group.
    static func setRewardState(
        _ state: RewardState,
        for devices: [Device],
        claimedBy: String = "",
        claimReference: String = "",
        claimedAt: Date? = nil
    ) async throws -> RewardResult {
        var payload: [String: Any] = [
            "device_ids": devices.map(\.id.uuidString),
            "reward_state": state.rawValue,
            "claimed_by": claimedBy.trimmed,
            "claim_reference": claimReference.trimmed,
        ]
        if let claimedAt {
            payload["claimed_at"] = ISO8601DateFormatter().string(from: claimedAt)
        }
        return try await client.post("/v1/devices/reward", json: payload)
    }

    // MARK: Aggregates

    static func overview() async throws -> ServerOverview {
        try await client.get("/v1/stats/overview")
    }

    /// Unauthenticated on the server, and must stay unauthenticated here: the
    /// Test Connection button is reachable from the login screen, so requiring
    /// a session would make it fail with "session has ended" instead of
    /// actually testing whether the server is reachable.
    static func health() async throws -> ServerHealth {
        try await client.get("/health", authenticated: false)
    }
}
