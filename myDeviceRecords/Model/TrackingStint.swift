//
//  TrackingStint.swift
//  myDeviceRecords
//
//  Previously tracked units (`/v1/devices/tracking/history`): one record per
//  spell a unit spent on the tracking board, kept after it comes off.
//
//  The board itself is `Device.trackedAt`, which the server clears when a unit
//  is taken off — so the board on its own forgets everything it held. These
//  records keep the IMEI, the line (number, ICCID) and the holder as they were
//  while it was watched, and whether that line was paid. Same data and rules
//  as the web app's "Previously tracked" page.
//

import Foundation

nonisolated struct TrackingStint: Decodable, Hashable, Identifiable, Sendable {
    let id: UUID
    /// nil once the unit has been purged from the inventory.
    let deviceID: UUID?
    let imei: String
    let make: String
    let model: String
    /// What the line was while the unit was watched — not necessarily now.
    let phoneNumber: String
    let iccid: String
    let assignedTo: String
    /// The server's label for the holder ("Unassigned" for a blank one).
    let holder: String
    let note: String
    let trackedAt: Date
    let trackedBy: String
    let releasedAt: Date?
    let releasedBy: String
    var paidAt: Date?
    var paidBy: String
    let isOpen: Bool
    var isPaid: Bool
    let hasLine: Bool

    enum CodingKeys: String, CodingKey {
        case id, imei, make, model, iccid, holder, note
        case deviceID = "device_id"
        case phoneNumber = "phone_number"
        case assignedTo = "assigned_to"
        case trackedAt = "tracked_at"
        case trackedBy = "tracked_by"
        case releasedAt = "released_at"
        case releasedBy = "released_by"
        case paidAt = "paid_at"
        case paidBy = "paid_by"
        case isOpen = "is_open"
        case isPaid = "is_paid"
        case hasLine = "has_line"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        deviceID = try c.decodeIfPresent(UUID.self, forKey: .deviceID)
        imei = try c.decodeIfPresent(String.self, forKey: .imei) ?? ""
        make = try c.decodeIfPresent(String.self, forKey: .make) ?? ""
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? ""
        phoneNumber = try c.decodeIfPresent(String.self, forKey: .phoneNumber) ?? ""
        iccid = try c.decodeIfPresent(String.self, forKey: .iccid) ?? ""
        assignedTo = try c.decodeIfPresent(String.self, forKey: .assignedTo) ?? ""
        holder = try c.decodeIfPresent(String.self, forKey: .holder) ?? ""
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        trackedAt = try c.decode(Date.self, forKey: .trackedAt)
        trackedBy = try c.decodeIfPresent(String.self, forKey: .trackedBy) ?? ""
        releasedAt = try c.decodeIfPresent(Date.self, forKey: .releasedAt)
        releasedBy = try c.decodeIfPresent(String.self, forKey: .releasedBy) ?? ""
        paidAt = try c.decodeIfPresent(Date.self, forKey: .paidAt)
        paidBy = try c.decodeIfPresent(String.self, forKey: .paidBy) ?? ""
        isOpen = try c.decodeIfPresent(Bool.self, forKey: .isOpen) ?? (releasedAt == nil)
        isPaid = try c.decodeIfPresent(Bool.self, forKey: .isPaid) ?? (paidAt != nil)
        hasLine = try c.decodeIfPresent(Bool.self, forKey: .hasLine)
            ?? !(phoneNumber.isEmpty && iccid.isEmpty)
    }

    /// The model's display name when the app knows it, the raw value when not.
    var modelName: String {
        DeviceModel(rawValue: model)?.displayName ?? model
    }

    var formattedIMEI: String {
        guard imei.count == 15 else { return imei }
        let chars = Array(imei)
        return "\(String(chars[0..<2])) \(String(chars[2..<8])) \(String(chars[8..<14])) \(String(chars[14]))"
    }

    var formattedPhoneNumber: String { Phone.formatDisplay(phoneNumber) }
    var formattedICCID: String { Phone.formatICCID(iccid) }
}

nonisolated struct TrackingHistoryPage: Decodable, Sendable {
    let items: [TrackingStint]
    let total: Int
    /// Counted before the paid filter, so every tab can show its count.
    let paid: Int
    let unpaid: Int
    let withLine: Int

    enum CodingKeys: String, CodingKey {
        case items, total, paid, unpaid
        case withLine = "with_line"
    }
}

// MARK: - Endpoints

enum TrackingHistoryAPI {
    private static var client: APIClient { .shared }

    enum PaidFilter: String, CaseIterable, Identifiable, Sendable {
        case all, paid, unpaid
        var id: String { rawValue }
        var displayName: String {
            switch self {
            case .all: "All"
            case .paid: "Paid"
            case .unpaid: "Not Paid"
            }
        }
    }

    /// Units that have come off the board, newest first.
    static func history(
        search: String = "",
        paid: PaidFilter = .all,
        withLine: Bool = false,
        limit: Int = 100,
        offset: Int = 0
    ) async throws -> TrackingHistoryPage {
        var query = [
            URLQueryItem(name: "state", value: "released"),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset)),
        ]
        let needle = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if !needle.isEmpty { query.append(URLQueryItem(name: "q", value: needle)) }
        if paid != .all { query.append(URLQueryItem(name: "paid", value: paid == .paid ? "true" : "false")) }
        if withLine { query.append(URLQueryItem(name: "with_line", value: "true")) }
        return try await client.get("/v1/devices/tracking/history", query: query)
    }

    /// Mark a past record's line paid or unpaid. History only — the unit's
    /// own paid flag describes its current cycle and is left alone.
    static func setPaid(_ stint: TrackingStint, paid: Bool) async throws -> TrackingStint {
        try await client.post(
            "/v1/devices/tracking/history/\(stint.id.uuidString)/paid",
            json: ["paid": paid]
        )
    }
}
