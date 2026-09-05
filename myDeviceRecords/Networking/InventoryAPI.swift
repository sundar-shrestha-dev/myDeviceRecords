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
    /// The database clock when the page was read. Passed back as
    /// `updated_since` on the next sync so a fast phone clock can't skip edits.
    let serverTime: Date?

    enum CodingKeys: String, CodingKey {
        case items, total, limit, offset
        case serverTime = "server_time"
    }
}

/// A full or incremental pull of the inventory.
nonisolated struct DeviceSync: Sendable {
    let items: [Device]
    let serverTime: Date?
    /// False when the server returned only rows changed since a cursor.
    let isComplete: Bool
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

/// `POST /v1/devices/tracking` — the units that moved on or off the board.
nonisolated struct TrackingResult: Decodable {
    let updated: Int
    let tracked: Bool
    let items: [Device]
}

/// `POST /v1/devices/paid` — the units whose payment state changed.
nonisolated struct PaidResult: Decodable {
    let updated: Int
    let paid: Bool
    let items: [Device]
}

/// `/v1/devices/bulk/*` — every unit the batch touched, as the server now has it.
nonisolated struct BulkResult: Decodable {
    let updated: Int
    let items: [Device]
}

nonisolated struct ServerHealth: Decodable {
    let status: String
    let database: String
}

// MARK: - API

enum InventoryAPI {
    private static var client: APIClient { .shared }
    private static let pageSize = 500

    private static let wireDate: Date.ISO8601FormatStyle =
        .init(includingFractionalSeconds: true)

    // MARK: Sync

    /// Every device. The API caps `limit` at 500, so pages are walked until
    /// the reported total is covered — the inventory is small, and a partial
    /// list would silently corrupt every dashboard aggregate.
    static func fetchAllDevices() async throws -> DeviceSync {
        let (items, serverTime) = try await walk(query: [])
        return DeviceSync(items: items, serverTime: serverTime, isComplete: true)
    }

    /// Only what changed since `cursor`, trashed units included so the caller
    /// can drop them. The cursor is the server's own clock from the previous
    /// response, never this device's.
    static func fetchChanges(since cursor: Date) async throws -> DeviceSync {
        let (items, serverTime) = try await walk(query: [
            URLQueryItem(name: "updated_since", value: wireDate.format(cursor)),
            URLQueryItem(name: "include_deleted", value: "true"),
        ])
        return DeviceSync(items: items, serverTime: serverTime, isComplete: false)
    }

    private static func walk(query: [URLQueryItem]) async throws -> ([Device], Date?) {
        var collected: [Device] = []
        var offset = 0
        var serverTime: Date?

        while true {
            let page: DevicePage = try await client.get(
                "/v1/devices",
                query: query + [
                    URLQueryItem(name: "limit", value: String(pageSize)),
                    URLQueryItem(name: "offset", value: String(offset)),
                    URLQueryItem(name: "sort", value: "newest"),
                ]
            )
            collected.append(contentsOf: page.items)
            // The first page's clock is the safe cursor: anything written
            // while later pages were being read is at or after it.
            if serverTime == nil { serverTime = page.serverTime }

            offset += pageSize
            if collected.count >= page.total || page.items.isEmpty { break }
        }

        return (collected, serverTime)
    }

    // MARK: Single unit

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

    /// Moves the unit to the server's trash — recoverable with `restore`.
    static func delete(_ device: Device) async throws {
        try await client.delete("/v1/devices/\(device.id.uuidString)")
    }

    /// Everything that has happened to one unit, newest first. Works for a
    /// unit in the trash too.
    static func history(for deviceID: UUID, limit: Int = 100) async throws -> [DeviceEvent] {
        try await client.get(
            "/v1/devices/\(deviceID.uuidString)/history",
            query: [URLQueryItem(name: "limit", value: String(limit))]
        )
    }

    // MARK: Bulk

    /// One status across a set, in one transaction. The server refuses the
    /// whole batch — 404 — if any id is unknown, so a half-applied change
    /// can't happen.
    static func setStatus(_ status: DeviceStatus, for devices: [Device]) async throws -> BulkResult {
        try await client.post(
            "/v1/devices/bulk/status",
            json: ["device_ids": devices.map(\.id.uuidString), "status": status.rawValue]
        )
    }

    /// The same field values across a set. `changes` uses the wire field
    /// names; the server ignores identity and reward fields by design.
    static func update(_ devices: [Device], changes: [String: Any]) async throws -> BulkResult {
        var payload = changes
        payload["device_ids"] = devices.map(\.id.uuidString)
        return try await client.patch("/v1/devices/bulk", json: payload)
    }

    static func delete(_ devices: [Device]) async throws -> BulkResult {
        try await client.post(
            "/v1/devices/bulk/delete",
            json: ["device_ids": devices.map(\.id.uuidString)]
        )
    }

    // MARK: Trash

    static func fetchTrash() async throws -> [Device] {
        let page: DevicePage = try await client.get(
            "/v1/devices/trash",
            query: [URLQueryItem(name: "limit", value: String(pageSize))]
        )
        return page.items
    }

    static func restore(_ device: Device) async throws -> Device {
        try await client.post("/v1/devices/\(device.id.uuidString)/restore", json: [:])
    }

    /// Irreversible. Only accepted for a unit already in the trash.
    static func purge(_ device: Device) async throws {
        try await client.delete("/v1/devices/trash/\(device.id.uuidString)")
    }

    static func emptyTrash() async throws {
        try await client.delete("/v1/devices/trash")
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

    // MARK: Tracking board

    /// Move a set of units onto the tracking board, or take them off.
    ///
    /// A set rather than one unit at a time, for the reason the reward call is:
    /// the board is normally filled from a selection, and one call per unit can
    /// leave half a batch on it with nothing saying which half.
    ///
    /// The note is ignored server-side when un-tracking — coming off the board
    /// clears it, since a note about why something was being watched is stale
    /// the moment it stops being watched.
    ///
    /// The board itself (`GET /v1/devices/tracking`, grouped by holder) is
    /// deliberately not wrapped: the app already holds every record, and
    /// `TrackingGroup.build` applies the same grouping rule locally, so going
    /// back to the network would only make the board stale relative to the row
    /// the user just acted on.
    static func setTracking(
        _ devices: [Device],
        tracked: Bool,
        note: String = ""
    ) async throws -> TrackingResult {
        try await client.post(
            "/v1/devices/tracking",
            json: [
                "device_ids": devices.map(\.id.uuidString),
                "tracked": tracked,
                "note": note.trimmed,
            ]
        )
    }

    // MARK: Billing

    /// Mark a set of units paid for the cycle they are in, or clear it.
    ///
    /// A set because a bill covers a person's whole group rather than one
    /// handset. `paidAt` records when the money actually moved rather than when
    /// somebody got round to ticking it; omitted, the server clock is used.
    static func setPaid(
        _ devices: [Device],
        paid: Bool,
        paidAt: Date? = nil
    ) async throws -> PaidResult {
        var payload: [String: Any] = [
            "device_ids": devices.map(\.id.uuidString),
            "paid": paid,
        ]
        if let paidAt { payload["paid_at"] = ISO8601DateFormatter().string(from: paidAt) }
        return try await client.post("/v1/devices/paid", json: payload)
    }

    // MARK: Activity

    /// The audit trail across the inventory, newest first.
    static func activity(
        kinds: [DeviceEvent.Kind] = [],
        actor: String? = nil,
        limit: Int = 100,
        offset: Int = 0
    ) async throws -> DeviceEventPage {
        var query = [
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset)),
        ]
        query += kinds.map { URLQueryItem(name: "event", value: $0.rawValue) }
        if let actor, !actor.isEmpty { query.append(URLQueryItem(name: "actor", value: actor)) }
        return try await client.get("/v1/activity", query: query)
    }

    // MARK: Saved views

    static func fetchViews() async throws -> [SavedView] {
        try await client.get("/v1/views")
    }

    static func createView(name: String, query: DeviceQuery, position: Int) async throws -> SavedView {
        try await client.post(
            "/v1/views",
            json: ["name": name.trimmed, "query": query.jsonObject, "position": position]
        )
    }

    static func updateView(
        _ view: SavedView, name: String? = nil, query: DeviceQuery? = nil, position: Int? = nil
    ) async throws -> SavedView {
        var payload: [String: Any] = [:]
        if let name { payload["name"] = name.trimmed }
        if let query { payload["query"] = query.jsonObject }
        if let position { payload["position"] = position }
        return try await client.patch("/v1/views/\(view.id.uuidString)", json: payload)
    }

    static func deleteView(_ view: SavedView) async throws {
        try await client.delete("/v1/views/\(view.id.uuidString)")
    }

    // MARK: Server

    /// Unauthenticated on the server, and must stay unauthenticated here: the
    /// Test Connection button is reachable from the login screen, so requiring
    /// a session would make it fail with "session has ended" instead of
    /// actually testing whether the server is reachable.
    static func health() async throws -> ServerHealth {
        try await client.get("/health", authenticated: false)
    }
}
