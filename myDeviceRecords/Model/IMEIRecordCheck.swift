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
    enum Status: String, Decodable, Sendable, CaseIterable, Identifiable, FallbackDecodable {
        case waiting, processing, successful, unsuccessful, failed

        var id: String { rawValue }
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
    /// The linked unit's line and SIM now, digits only. Nil on older servers.
    let phoneNumber: String?
    let iccid: String?

    enum CodingKeys: String, CodingKey {
        case id, query, status, amount, carrier, properties, reused, suggested, iccid
        case phoneNumber = "phone_number"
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

// MARK: - Identifier

/// What the standalone lookup accepts: an IMEI, or a serial for the services
/// that take one. Same rule as the server and the web page, so a value is
/// refused here before it can be charged for and refused there.
nonisolated enum IMEICheckIdentifier {
    /// Strips the separators people paste in (`35 123456 789012 3`, `F2LX-…`).
    static func normalize(_ raw: String) -> String {
        raw.filter { !$0.isWhitespace && !"-/.".contains($0) }.uppercased()
    }

    /// Why a normalized value can't be checked, or nil when it can (or is empty).
    static func problem(_ value: String) -> String? {
        if value.isEmpty { return nil }
        if value.allSatisfy(\.isNumber) {
            if value.count != 15 { return "An IMEI has 15 digits; this has \(value.count)." }
            if !Luhn.isValid(value) { return "That IMEI fails its checksum — check for a mistyped digit." }
            return nil
        }
        let isSerial = (8...14).contains(value.count)
            && value.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return isSerial ? nil : "A serial number is 8–14 letters and digits."
    }
}

// MARK: - Lookup

/// What the IMEI Check lookup accepts, and how it finds the handset to check.
///
/// The provider only ever checks an IMEI or a serial. People also know a unit
/// by its SIM (ICCID) or its line (mobile number), so those are accepted too
/// and resolved to the inventory unit carrying them — the check then runs on
/// that unit's IMEI. Mirrors `src/lib/imeiLookup.ts` in the web app, so both
/// read an input the same way.
nonisolated struct IMEILookup: Hashable, Sendable {
    enum Kind: String, Hashable, Sendable {
        case imei, serial, iccid, phone

        var label: String {
            switch self {
            case .imei: "IMEI"
            case .serial: "Serial"
            case .iccid: "ICCID"
            case .phone: "Mobile number"
            }
        }
    }

    let kind: Kind
    /// Normalized the way the server stores it.
    let value: String

    /// An ICCID or a number names a SIM or a line, not a handset.
    var isLine: Bool { kind == .iccid || kind == .phone }

    /// `469-555-0142`, `8901 2600 …` — as people write it.
    var formatted: String {
        switch kind {
        case .phone: Phone.formatDisplay(value)
        case .iccid: Phone.formatICCID(value)
        case .imei, .serial: value
        }
    }

    /// Reads an input as one of the four kinds, or says why it can't be.
    /// Both nil for an empty input.
    static func classify(_ raw: String) -> (lookup: IMEILookup?, problem: String?) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return (nil, nil) }

        // Separators people paste numbers with. `+` and `()` only ever mean a phone.
        let numberCharacters = CharacterSet(charactersIn: "0123456789 -/.()+").union(.whitespaces)
        if trimmed.unicodeScalars.allSatisfy(numberCharacters.contains) {
            let digits = trimmed.filter { $0.isASCII && $0.isNumber }
            let writtenAsPhone = trimmed.contains { "+()".contains($0) }
            if !writtenAsPhone, digits.count == 15 {
                return Luhn.isValid(digits)
                    ? (IMEILookup(kind: .imei, value: digits), nil)
                    : (nil, "That IMEI fails its checksum — check for a mistyped digit.")
            }
            if !writtenAsPhone, digits.count == 19 || digits.count == 20 {
                return digits.hasPrefix("89")
                    ? (IMEILookup(kind: .iccid, value: digits), nil)
                    : (nil, "An ICCID starts with 89 — check for a mistyped digit.")
            }
            let line = Phone.normalize(digits)
            if line.count == 10 { return (IMEILookup(kind: .phone, value: line), nil) }
            // A bare run of digits that is none of the above. Serials always
            // carry letters, so it can't be one.
            return (nil, "\(digits.count) digits isn't an IMEI (15), an ICCID (19–20) or a mobile number (10).")
        }

        let serial = IMEICheckIdentifier.normalize(trimmed)
        if IMEICheckIdentifier.problem(serial) == nil {
            return (IMEILookup(kind: .serial, value: serial), nil)
        }
        return (nil, "Enter an IMEI, a serial (8–14 letters and digits), an ICCID or a mobile number.")
    }

    /// Every unit the lookup points at. More than one is a real possibility for a line or SIM.
    func devices(in devices: [Device]) -> [Device] {
        devices.filter { device in
            switch kind {
            case .imei: device.imei == value || device.imei2 == value
            case .serial: device.serialNumber.uppercased() == value
            case .iccid: Phone.normalizeICCID(device.iccid) == value
            case .phone: Phone.normalize(device.phoneNumber) == value
            }
        }
    }

    /// What the provider is sent for a unit: its IMEI, else its serial. Empty when it has neither.
    static func checkIdentifier(for device: Device) -> String {
        device.imei.isEmpty ? IMEICheckIdentifier.normalize(device.serialNumber) : device.imei
    }
}

// MARK: - Provider connection (admin)

/// The server's own test of its imeicheck.net key. Free: it only reads the
/// account. Turns "the key was rejected" into the specific fix.
nonisolated struct IMEICheckDiagnosis: Decodable, Sendable {
    let configured: Bool
    /// Enough of the loaded key to recognise it, never enough to use it.
    let keyHint: String
    let baseURL: String
    /// This server's public IP — what an imeicheck.net whitelist must contain.
    let outboundIP: String
    /// Hidden or non-ASCII characters in the key. Absent on older servers.
    let keyProblems: [String]?
    let ok: Bool
    /// unauthenticated · ip_not_allowed · api_disabled · client_blocked · not_configured
    let code: String
    let message: String
    let account: [String: JSONValue]?

    enum CodingKeys: String, CodingKey {
        case configured, ok, code, message, account
        case keyHint = "key_hint"
        case baseURL = "base_url"
        case outboundIP = "outbound_ip"
        case keyProblems = "key_problems"
    }

    var balance: String? {
        guard let value = account?["balance"], !value.isEmpty else { return nil }
        return value.displayText
    }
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

    /// Everything already asked about one IMEI or serial, linked to a unit or not.
    static func history(forIdentifier identifier: String, limit: Int = 10) async throws -> [IMEIRecordCheck] {
        let page: IMEIRecordCheckPage = try await client.get(
            "/v1/imei-checks",
            query: [
                URLQueryItem(name: "imei", value: identifier),
                URLQueryItem(name: "limit", value: String(limit)),
            ]
        )
        return page.items
    }

    /// Every stored check, newest first — the fleet-wide history.
    ///
    /// `phone` and `iccid` find the checks about the unit carrying that line
    /// or SIM; given together, the unit must carry both. `text` also reaches a
    /// linked unit's line and SIM when it looks like a number.
    static func search(
        text: String = "",
        phone: String? = nil,
        iccid: String? = nil,
        status: IMEIRecordCheck.Status? = nil,
        serviceID: Int? = nil,
        limit: Int = 50,
        offset: Int = 0
    ) async throws -> IMEIRecordCheckPage {
        var query = [
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset)),
        ]
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { query.append(URLQueryItem(name: "q", value: text)) }
        if let phone, !phone.isEmpty { query.append(URLQueryItem(name: "phone", value: phone)) }
        if let iccid, !iccid.isEmpty { query.append(URLQueryItem(name: "iccid", value: iccid)) }
        if let status { query.append(URLQueryItem(name: "status", value: status.rawValue)) }
        if let serviceID { query.append(URLQueryItem(name: "service_id", value: String(serviceID))) }
        return try await client.get("/v1/imei-checks", query: query)
    }

    /// Charged unless the server reuses a recent stored answer (`reused`).
    static func run(device: Device, serviceID: Int, refresh: Bool = false) async throws -> IMEIRecordCheck {
        // The serial stands in when there is no IMEI — several services accept one.
        try await run(
            identifier: device.imei.isEmpty ? device.serialNumber : device.imei,
            deviceID: device.id,
            serviceID: serviceID,
            refresh: refresh
        )
    }

    /// Runs a check for any identifier. Without a unit the server links the
    /// report to the one unit carrying it, or leaves it unlinked.
    static func run(
        identifier: String, deviceID: UUID?, serviceID: Int, refresh: Bool = false
    ) async throws -> IMEIRecordCheck {
        var body: [String: Any] = [
            "imei": identifier,
            "service_id": serviceID,
            "refresh": refresh,
        ]
        if let deviceID { body["device_id"] = deviceID.uuidString }
        return try await client.post("/v1/imei-checks", json: body, slow: true)
    }

    /// Admin only. Never fails with the provider's error — it reports it.
    static func diagnose() async throws -> IMEICheckDiagnosis {
        try await client.get("/v1/imei-checks/diagnose")
    }

    /// Re-read a pending check. Free — it fetches, it never re-runs.
    static func refresh(_ check: IMEIRecordCheck) async throws -> IMEIRecordCheck {
        try await client.post("/v1/imei-checks/\(check.id.uuidString)/refresh", json: [:], slow: true)
    }
}
