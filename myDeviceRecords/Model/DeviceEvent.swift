//
//  DeviceEvent.swift
//  myDeviceRecords
//
//  One entry in a unit's history: who did what, and the field-level diff.
//  Mirrors `device_events` on the server.
//

import SwiftUI

// MARK: - JSON value

/// A JSON scalar or container, for the halves of a diff.
///
/// The server records every column's before/after value, and those columns
/// are strings, booleans, timestamps and one JSON object (`byod_checks`).
/// A closed enum decodes all of them without a schema and renders each the
/// way a person would want to read it.
nonisolated indirect enum JSONValue: Decodable, Hashable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case null
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    var isEmpty: Bool {
        switch self {
        case .null: true
        case .string(let text): text.isEmpty
        case .array(let items): items.isEmpty
        case .object(let members): members.isEmpty
        default: false
        }
    }

    /// Short, human text. Timestamps become dates; empty values read as "—".
    var displayText: String {
        switch self {
        case .null: return "—"
        case .bool(let flag): return flag ? "Yes" : "No"
        case .number(let number):
            return number == number.rounded() ? String(Int(number)) : String(number)
        case .string(let text):
            if text.isEmpty { return "—" }
            if let date = Self.parseDate(text) {
                return date.formatted(date: .abbreviated, time: .omitted)
            }
            return text
        case .array(let items): return items.isEmpty ? "—" : "\(items.count) items"
        case .object(let members):
            return members.isEmpty ? "—" : members.keys.sorted().joined(separator: ", ")
        }
    }

    private static func parseDate(_ text: String) -> Date? {
        // Only strings that look like a timestamp are tried, so an IMEI or a
        // remark never pays for two failed parses.
        guard text.count >= 19, text[text.index(text.startIndex, offsetBy: 4)] == "-" else {
            return nil
        }
        let withFraction = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        return (try? withFraction.parse(text)) ?? (try? Date.ISO8601FormatStyle().parse(text))
    }
}

// MARK: - Change

nonisolated struct FieldChange: Decodable, Hashable, Sendable {
    let from: JSONValue
    let to: JSONValue
}

// MARK: - Event

nonisolated struct DeviceEvent: Identifiable, Decodable, Hashable, Sendable {
    enum Kind: String, Decodable, Sendable, FallbackDecodable {
        case created, updated, deleted, restored, purged, imported
        case statusChanged = "status_changed"
        case rewardChanged = "reward_changed"
        case unknown

        static var decodingFallback: Kind { .unknown }
    }

    let id: Int
    let deviceID: UUID?
    let imei: String
    let kind: Kind
    let actorUsername: String
    let changes: [String: FieldChange]
    let detail: String
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, imei, changes, detail
        case deviceID = "device_id"
        case kind = "event"
        case actorUsername = "actor_username"
        case createdAt = "created_at"
    }

    // MARK: Presentation

    var title: String {
        switch kind {
        case .created: "Added"
        case .updated: changes.count == 1 ? "Edited \(Self.fieldName(changes.keys.first!))" : "Edited"
        case .statusChanged: "Status → \(changes["status"]?.to.displayText.replacingOccurrences(of: "_", with: " ") ?? "changed")"
        case .rewardChanged: "Reward → \(changes["reward_state"]?.to.displayText ?? "changed")"
        case .deleted: "Moved to trash"
        case .restored: "Restored"
        case .purged: "Deleted permanently"
        case .imported: detail.hasPrefix("updated") ? "Updated by import" : "Imported"
        case .unknown: "Changed"
        }
    }

    var symbol: String {
        switch kind {
        case .created: "plus.circle.fill"
        case .updated: "pencil.circle.fill"
        case .statusChanged: "arrow.right.circle.fill"
        case .rewardChanged: "gift.circle.fill"
        case .deleted: "trash.circle.fill"
        case .restored: "arrow.uturn.backward.circle.fill"
        case .purged: "xmark.circle.fill"
        case .imported: "square.and.arrow.down.fill"
        case .unknown: "circle.fill"
        }
    }

    @MainActor var tint: Color {
        switch kind {
        case .created, .imported: .green
        case .updated: Theme.accent
        case .statusChanged: .indigo
        case .rewardChanged: .purple
        case .deleted, .purged: .red
        case .restored: .orange
        case .unknown: .secondary
        }
    }

    var actorDisplay: String { actorUsername.isEmpty ? "system" : "@\(actorUsername)" }

    /// Whether the detail is worth a line of its own rather than repeating the title.
    var hasDetail: Bool { !detail.isEmpty && kind != .imported }

    /// The diff as readable lines, worst-first by nothing in particular —
    /// alphabetical, so the same edit always reads the same way.
    var changeLines: [ChangeLine] {
        changes.keys.sorted().map { key in
            let change = changes[key]!
            return ChangeLine(
                field: Self.fieldName(key),
                from: change.from.displayText,
                to: change.to.displayText
            )
        }
    }

    nonisolated struct ChangeLine: Identifiable, Hashable, Sendable {
        let field: String
        let from: String
        let to: String
        var id: String { field }
    }

    static func fieldName(_ key: String) -> String {
        switch key {
        case "imei": "IMEI"
        case "imei2": "Second IMEI"
        case "serial_number": "Serial"
        case "lock_state": "SIM lock"
        case "is_used": "Used"
        case "phone_number": "Phone number"
        case "iccid": "ICCID"
        case "assigned_to": "Assigned to"
        case "is_primary": "Primary line"
        case "reward_state": "Reward state"
        case "claimed_by": "Claimed by"
        case "claim_reference": "Claim reference"
        case "claimed_at": "Claimed on"
        case "is_non_us": "Non-US"
        case "discovered_at": "Discovered"
        case "used_at": "Used on"
        case "billing_cycle_at": "Billing cycle"
        case "byod_checks": "Carrier checks"
        case "date_added": "Date added"
        default: key.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
}

/// Paged envelope from `GET /v1/activity`.
nonisolated struct DeviceEventPage: Decodable, Sendable {
    let items: [DeviceEvent]
    let total: Int
    let limit: Int
    let offset: Int
}
