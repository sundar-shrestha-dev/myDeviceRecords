//
//  InventoryAPI.swift
//  myDeviceRecords
//
//  Endpoint wrappers. Everything the app needs from /v1, in one place.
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

    enum CodingKeys: String, CodingKey {
        case total, active, available, claimed, installed, blacklisted, locked, used, flagged
        case deploymentRate = "deployment_rate"
        case healthScore = "health_score"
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
