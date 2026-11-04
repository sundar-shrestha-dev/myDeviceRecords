//
//  IMEIRecordCheck.swift
//  myDeviceRecords
//
//  Paid IMEI record checks from imeicheck.net — blacklist, SIM lock, Find My,
//  iCloud, carrier, warranty — run and stored by our server (`/v1/imei-checks`).
//
//  The provider key lives on the server, never in the app. The server also
//  stores every report against the unit, reuses a recent answer instead of
//  paying twice, and works out what the report would change on the record —
//  so the iOS and web apps propose exactly the same thing.
//

import SwiftUI

// MARK: - Catalogue

nonisolated struct IMEICheckService: Decodable, Hashable, Identifiable, Sendable {
    let id: Int
    let title: String
    /// USD as a decimal string. Informational — the stored `amount` is what was charged.
    let price: String
    let description: String
    /// Makes the service answers for; empty means any device.
    let makes: [String]
    let isTest: Bool

    enum CodingKeys: String, CodingKey {
        case id, title, price, description, makes
        case isTest = "is_test"
    }

    /// Rank for one unit: its make's services, then any-make, then mocks.
    /// `nil` means not offered for this make at all.
    func rank(for make: DeviceMake) -> Int? {
        if isTest { return 2 }
        if makes.isEmpty { return 1 }
        return makes.contains(make.rawValue) ? 0 : nil
    }
}

nonisolated struct IMEICheckServices: Decodable, Sendable {
    /// False when the server has no provider key — the feature is off.
    let configured: Bool
    let adminOnly: Bool
    let reuseDays: Int
    let defaults: [String: Int]
    let services: [IMEICheckService]

    enum CodingKeys: String, CodingKey {
        case configured, defaults, services
        case adminOnly = "admin_only"
        case reuseDays = "reuse_days"
    }

    func offered(for make: DeviceMake) -> [IMEICheckService] {
        services
            .compactMap { service in service.rank(for: make).map { (service, $0) } }
            .sorted { $0.1 < $1.1 }
            .map(\.0)
    }

    func defaultService(for make: DeviceMake) -> Int? {
        defaults[make.rawValue] ?? offered(for: make).first?.id
    }
}

// MARK: - Report

nonisolated struct IMEIRecordCheck: Decodable, Hashable, Identifiable, Sendable {
    enum Status: String, Decodable, Sendable, FallbackDecodable {
        case waiting, processing, successful, unsuccessful, failed
        // A state the provider adds later reads as still running, so the app
        // offers a refresh instead of trusting an answer that isn't one.
        static var decodingFallback: Status { .processing }

        var displayName: String {
            switch self {
            case .successful: "Found"
            case .unsuccessful: "No record found"
            case .failed: "Provider error"
            case .waiting: "Queued"
            case .processing: "Processing"
            }
        }

        var tint: Color {
            switch self {
            case .successful: .green
            case .unsuccessful: .orange
            case .failed: .red
            case .waiting, .processing: .secondary
            }
        }
    }

    let id: UUID
    let deviceID: UUID?
    let query: String
    let serviceID: Int
    let serviceTitle: String
    let status: Status
    /// USD as a decimal string ("0.06").
    let amount: String

    let modelDescription: String
    let blacklistStatus: String
    let simLock: String
    let findMy: String
    let icloudStatus: String
    let usBlockStatus: String
    let carrier: String
    let purchaseCountry: String
    let warrantyStatus: String

    /// The provider's payload, untouched. Keys vary by service.
    let properties: [String: JSONValue]
    let requestedBy: String
    let createdAt: Date
    let isFinal: Bool
    /// True when a stored answer was handed back instead of paying again.
    let reused: Bool
    /// Record fields the linked unit disagrees with, and what this check says.
    var suggested: [String: String]

    enum CodingKeys: String, CodingKey {
        case id, query, status, amount, carrier, properties, reused, suggested
        case deviceID = "device_id"
        case serviceID = "service_id"
        case serviceTitle = "service_title"
        case modelDescription = "model_description"
        case blacklistStatus = "blacklist_status"
        case simLock = "sim_lock"
        case findMy = "find_my"
        case icloudStatus = "icloud_status"
        case usBlockStatus = "us_block_status"
        case purchaseCountry = "purchase_country"
        case warrantyStatus = "warranty_status"
        case requestedBy = "requested_by"
        case createdAt = "created_at"
        case isFinal = "is_final"
    }

    // MARK: Headline facts

    struct Fact: Hashable, Identifiable {
        let label: String
        let value: String
        let tint: Color?
        var id: String { label }
    }

    /// The facts worth a row, in reading order, with the reported ones only.
    var facts: [Fact] {
        let rows: [(String, String, Color?)] = [
            ("Model", modelDescription, nil),
            ("Blacklist", blacklistStatus, Self.cleanTint(blacklistStatus)),
            ("SIM lock", simLock, simLock.lowercased().contains("unlock") ? .green : .orange),
            // Find My on means the seller hasn't released it.
            ("Find My", findMy, findMy.lowercased() == "off" ? .green : findMy.lowercased() == "on" ? .orange : nil),
            ("iCloud", icloudStatus, Self.cleanTint(icloudStatus)),
            ("US block", usBlockStatus, Self.cleanTint(usBlockStatus)),
            ("Carrier", carrier, nil),
            ("Purchase country", purchaseCountry, nil),
            ("Warranty", warrantyStatus, nil),
        ]
        return rows.filter { !$0.1.isEmpty }.map { Fact(label: $0.0, value: $0.1, tint: $0.2) }
    }

    private static func cleanTint(_ value: String) -> Color? {
        let text = value.lowercased()
        if text.isEmpty { return nil }
        return text.contains("clean") || text.hasPrefix("not") || text == "off" ? .green : .red
    }

    /// The record with this report's suggestions applied — nothing else touched.
    func applying(to device: Device) -> Device {
        var updated = device
        if let raw = suggested["blacklist"], let value = BlacklistState(rawValue: raw) {
            updated.blacklist = value
        }
        if let raw = suggested["lock_state"], let value = LockState(rawValue: raw) {
            updated.lock = value
        }
        return updated
    }

    /// `camelCase` / `apple/region` → `Camel case` / `Apple region`.
    static func humanize(_ key: String) -> String {
        var out = ""
        var previous: Character?
        for character in key {
            if character == "/" || character == "_" {
                out.append(" ")
            } else if character.isUppercase, let previous, previous.isLowercase || previous.isNumber {
                out.append(" ")
                out.append(Character(character.lowercased()))
            } else {
                out.append(Character(character.lowercased()))
            }
            previous = character
        }
        return out.prefix(1).uppercased() + out.dropFirst()
    }
}

nonisolated struct IMEIRecordCheckPage: Decodable, Sendable {
    let items: [IMEIRecordCheck]
    let total: Int
}

// MARK: - Endpoints

enum IMEICheckAPI {
    private static var client: APIClient { .shared }

    static func services() async throws -> IMEICheckServices {
        try await client.get("/v1/imei-checks/services")
    }

    static func history(for deviceID: UUID, limit: Int = 20) async throws -> [IMEIRecordCheck] {
        let page: IMEIRecordCheckPage = try await client.get(
            "/v1/imei-checks",
            query: [
                URLQueryItem(name: "device_id", value: deviceID.uuidString),
                URLQueryItem(name: "limit", value: String(limit)),
            ]
        )
        return page.items
    }

    /// Charged unless the server reuses a recent stored answer (`reused`).
    static func run(device: Device, serviceID: Int, refresh: Bool = false) async throws -> IMEIRecordCheck {
        try await client.post(
            "/v1/imei-checks",
            json: [
                "device_id": device.id.uuidString,
                // The serial stands in when there is no IMEI — several
                // services accept one.
                "imei": device.imei.isEmpty ? device.serialNumber : device.imei,
                "service_id": serviceID,
                "refresh": refresh,
            ],
            slow: true
        )
    }

    /// Re-read a pending check. Free — it fetches, it never re-runs.
    static func refresh(_ check: IMEIRecordCheck) async throws -> IMEIRecordCheck {
        try await client.post("/v1/imei-checks/\(check.id.uuidString)/refresh", json: [:], slow: true)
    }
}
