//
//  Device.swift
//  myDeviceRecords
//
//  The inventory record. Enum raw values are the API's wire format, so a JSON
//  payload decodes straight into these types with no translation layer.
//

import SwiftUI

nonisolated struct Device: Identifiable, Hashable, Codable, Sendable {
    var id: UUID = UUID()
    var imei: String
    var model: DeviceModel
    var activation: Activation
    var blacklist: BlacklistState
    var storage: StorageTier
    var color: DeviceColor
    var country: String
    var isUsed: Bool
    var lock: LockState
    var status: DeviceStatus
    var carrier: String
    var remark: String
    var dateAdded: Date

    enum CodingKeys: String, CodingKey {
        case id, imei, model, activation, blacklist, storage, color, status
        case country, carrier, remark
        case isUsed = "is_used"
        case lock = "lock_state"
        case dateAdded = "date_added"
    }

    static func blank() -> Device {
        Device(
            imei: "",
            model: .iPhone17ProMax,
            activation: .active,
            blacklist: .clean,
            storage: .gb256,
            color: .blue,
            country: "USA",
            isUsed: false,
            lock: .unlocked,
            status: .notInstalled,
            carrier: "",
            remark: "",
            dateAdded: Date()
        )
    }

    /// Last 6 of the IMEI — how units get referred to out loud.
    var shortIMEI: String { String(imei.suffix(6)) }

    /// 15-digit IMEIs read far more easily in 2-6-6-1 blocks (TAC / serial / check).
    var formattedIMEI: String {
        guard imei.count == 15 else { return imei }
        let digits = Array(imei)
        return "\(String(digits[0..<2])) \(String(digits[2..<8])) "
             + "\(String(digits[8..<14])) \(digits[14])"
    }

    var displayCountry: String {
        country.trimmingCharacters(in: .whitespaces).isEmpty ? "Unknown" : country
    }

    /// Body for POST/PATCH. The server owns id and timestamps.
    var writePayload: [String: Any] {
        [
            "imei": imei,
            "model": model.rawValue,
            "activation": activation.rawValue,
            "blacklist": blacklist.rawValue,
            "storage": storage.rawValue,
            "color": color.rawValue,
            "lock_state": lock.rawValue,
            "status": status.rawValue,
            "country": displayCountry,
            "carrier": carrier,
            "remark": remark,
            "is_used": isUsed,
            "date_added": ISO8601DateFormatter().string(from: dateAdded),
        ]
    }
}

// MARK: - Facet protocol

/// Anything the inventory can be filtered or grouped by.
protocol DeviceFacet: RawRepresentable, CaseIterable, Hashable, Identifiable
where RawValue == String {
    var displayName: String { get }
    var symbol: String { get }
    var tint: Color { get }
}

extension DeviceFacet {
    var id: String { rawValue }
}

// MARK: - Model

nonisolated enum DeviceModel: String, Codable, CaseIterable, Hashable, DeviceFacet, Sendable {
    case iPhone17ProMax = "iphone_17_pro_max"
    case iPhone17Pro    = "iphone_17_pro"
    case iPhone17Air    = "iphone_17_air"
    case iPadProM5      = "ipad_pro_m5"
    case iPadPro11M5    = "ipad_pro_11_m5"
    case other          = "other"

    var displayName: String {
        switch self {
        case .iPhone17ProMax: "iPhone 17 Pro Max"
        case .iPhone17Pro:    "iPhone 17 Pro"
        case .iPhone17Air:    "iPhone Air"
        case .iPadProM5:      "iPad Pro 13″ M5"
        case .iPadPro11M5:    "iPad Pro 11″ M5"
        case .other:          "Other"
        }
    }

    var shortName: String {
        switch self {
        case .iPhone17ProMax: "17 PM"
        case .iPhone17Pro:    "17 Pro"
        case .iPhone17Air:    "Air"
        case .iPadProM5:      "iPad Pro"
        case .iPadPro11M5:    "iPad 11″"
        case .other:          "Other"
        }
    }

    var symbol: String { isTablet ? "ipad.landscape" : "iphone.gen3" }
    var isTablet: Bool { self == .iPadProM5 || self == .iPadPro11M5 }
    var tint: Color { isTablet ? .teal : Theme.accent }

    /// Normalizes the shorthand used in the source spreadsheet.
    static func parse(_ raw: String) -> DeviceModel {
        let squashed = raw.trimmed.lowercased().replacingOccurrences(of: " ", with: "")
        if squashed.contains("ipadpro11") { return .iPadPro11M5 }
        if squashed.contains("ipadpro") { return .iPadProM5 }
        if squashed.contains("air") { return .iPhone17Air }
        if ["17pm", "17promax", "iphone17promax"].contains(squashed) { return .iPhone17ProMax }
        if ["17p", "17pro", "iphone17pro"].contains(squashed) { return .iPhone17Pro }
        return .other
    }
}

// MARK: - Activation

nonisolated enum Activation: String, Codable, CaseIterable, Hashable, DeviceFacet, Sendable {
    case active = "active"
    case nonActive = "non_active"

    var displayName: String { self == .active ? "Active" : "Non-Active" }
    var symbol: String { self == .active ? "checkmark.seal.fill" : "moon.zzz.fill" }
    var tint: Color { self == .active ? .mint : .secondary }

    static func parse(_ raw: String) -> Activation {
        raw.trimmed.lowercased().hasPrefix("non") ? .nonActive : .active
    }
}

// MARK: - Blacklist

nonisolated enum BlacklistState: String, Codable, CaseIterable, Hashable, DeviceFacet, Sendable {
    case clean = "clean"
    case blacklisted = "blacklisted"
    case unknown = "unknown"

    var displayName: String {
        switch self {
        case .clean: "Clean"
        case .blacklisted: "Blacklisted"
        case .unknown: "Unverified"
        }
    }

    var symbol: String {
        switch self {
        case .clean: "checkmark.shield.fill"
        case .blacklisted: "exclamationmark.octagon.fill"
        case .unknown: "questionmark.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .clean: .green
        case .blacklisted: .red
        case .unknown: .orange
        }
    }

    static func parse(_ raw: String) -> BlacklistState {
        switch raw.trimmed.lowercased() {
        case "clean": .clean
        case "blacklisted": .blacklisted
        default: .unknown
        }
    }
}

// MARK: - Storage

nonisolated enum StorageTier: String, Codable, CaseIterable, Hashable, DeviceFacet, Sendable {
    case gb256 = "gb_256"
    case gb512 = "gb_512"
    case tb1   = "tb_1"
    case tb2   = "tb_2"

    var displayName: String {
        switch self {
        case .gb256: "256 GB"
        case .gb512: "512 GB"
        case .tb1: "1 TB"
        case .tb2: "2 TB"
        }
    }

    /// Sorts by capacity rather than alphabetically.
    var gigabytes: Int {
        switch self {
        case .gb256: 256
        case .gb512: 512
        case .tb1: 1024
        case .tb2: 2048
        }
    }

    var symbol: String { "internaldrive.fill" }
    var tint: Color { .indigo }

    static func parse(_ raw: String) -> StorageTier {
        switch raw.trimmed.lowercased().replacingOccurrences(of: " ", with: "") {
        case "512gb": .gb512
        case "1tb": .tb1
        case "2tb": .tb2
        default: .gb256
        }
    }
}

// MARK: - Colour

nonisolated enum DeviceColor: String, Codable, CaseIterable, Hashable, DeviceFacet, Sendable {
    case blue = "blue"
    case orange = "orange"
    case silver = "silver"
    case spaceBlack = "space_black"

    var displayName: String {
        switch self {
        case .blue: "Deep Blue"
        case .orange: "Cosmic Orange"
        case .silver: "Silver"
        case .spaceBlack: "Space Black"
        }
    }

    var symbol: String { "paintpalette.fill" }

    /// Steel rather than true silver — a near-white swatch disappears against
    /// a light card.
    var tint: Color {
        switch self {
        case .blue: Color(red: 0.16, green: 0.30, blue: 0.53)
        case .orange: Color(red: 0.94, green: 0.47, blue: 0.16)
        case .silver: Color(red: 0.58, green: 0.62, blue: 0.68)
        case .spaceBlack: Color(red: 0.17, green: 0.17, blue: 0.19)
        }
    }

    /// The source sheet writes Space Black as both "SBLK" and "Space Black".
    static func parse(_ raw: String) -> DeviceColor {
        switch raw.trimmed.lowercased() {
        case "sblk", "space black", "spaceblack", "black": .spaceBlack
        case "orange", "cosmic orange": .orange
        case "silver": .silver
        default: .blue
        }
    }
}

// MARK: - Lock

nonisolated enum LockState: String, Codable, CaseIterable, Hashable, DeviceFacet, Sendable {
    case unlocked = "unlocked"
    case locked = "locked"

    var displayName: String { self == .locked ? "Locked" : "Unlocked" }
    var symbol: String { self == .locked ? "lock.fill" : "lock.open.fill" }
    var tint: Color { self == .locked ? .orange : .green }

    static func parse(_ raw: String) -> LockState {
        raw.trimmed.lowercased() == "locked" ? .locked : .unlocked
    }
}

// MARK: - Pipeline status

nonisolated enum DeviceStatus: String, Codable, CaseIterable, Hashable, DeviceFacet, Sendable {
    case notInstalled   = "not_installed"
    case inProgress     = "in_progress"
    case installed      = "installed"
    case claimedTMobile = "claimed_tmobile"
    case claimedATT     = "claimed_att"
    case claimedVerizon = "claimed_verizon"
    case blacklisted    = "blacklisted"

    var displayName: String {
        switch self {
        case .notInstalled: "Not Installed"
        case .inProgress: "In Progress"
        case .installed: "Installed"
        case .claimedTMobile: "Claimed · T-Mobile"
        case .claimedATT: "Claimed · AT&T"
        case .claimedVerizon: "Claimed · Verizon"
        case .blacklisted: "Blacklisted"
        }
    }

    var shortName: String {
        switch self {
        case .notInstalled: "Not Installed"
        case .inProgress: "In Progress"
        case .installed: "Installed"
        case .claimedTMobile: "T-Mobile"
        case .claimedATT: "AT&T"
        case .claimedVerizon: "Verizon"
        case .blacklisted: "Blacklisted"
        }
    }

    var symbol: String {
        switch self {
        case .notInstalled: "tray"
        case .inProgress: "clock.badge.checkmark"
        case .installed: "checkmark.circle.fill"
        case .claimedTMobile, .claimedATT, .claimedVerizon: "flag.pattern.checkered"
        case .blacklisted: "exclamationmark.octagon.fill"
        }
    }

    var tint: Color {
        switch self {
        case .notInstalled: .gray
        case .inProgress: .yellow
        case .installed: .green
        case .claimedTMobile: Color(red: 0.90, green: 0.13, blue: 0.53)
        case .claimedATT: Color(red: 0.00, green: 0.60, blue: 0.90)
        case .claimedVerizon: Color(red: 0.85, green: 0.16, blue: 0.20)
        case .blacklisted: .red
        }
    }

    var isClaimed: Bool {
        self == .claimedTMobile || self == .claimedATT || self == .claimedVerizon
    }

    /// Position in the fulfillment funnel — orders charts and group sections.
    var stage: Int {
        switch self {
        case .notInstalled: 0
        case .inProgress: 1
        case .installed: 2
        case .claimedTMobile, .claimedATT, .claimedVerizon: 3
        case .blacklisted: 4
        }
    }

    /// The source sheet is inconsistent about spacing:
    /// "Claimed -T-mobile" vs "Claimed - AT&T".
    static func parse(_ raw: String) -> DeviceStatus {
        let squashed = raw.trimmed.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "")
        if squashed.contains("tmobile") { return .claimedTMobile }
        if squashed.contains("at&t") || squashed.contains("att") { return .claimedATT }
        if squashed.contains("verizon") { return .claimedVerizon }
        if squashed.contains("blacklist") { return .blacklisted }
        if squashed.contains("inprogress") { return .inProgress }
        if squashed.contains("notinstalled") { return .notInstalled }
        if squashed.contains("installed") { return .installed }
        return .notInstalled
    }
}

// MARK: - Helpers

nonisolated extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
