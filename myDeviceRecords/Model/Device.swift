//
//  Device.swift
//  myDeviceRecords
//
//  The inventory record. Enum raw values are the API's wire format, so a JSON
//  payload decodes straight into these types with no translation layer.
//

import SwiftUI

// MARK: - Tolerant decoding

/// A wire enum that absorbs values it doesn't know about.
///
/// The server's vocabularies are CHECK-constrained but they do grow — a new
/// handset ships and `model` gains a member. Without a fallback, one unknown
/// string throws and takes the whole page of results down with it, which turns
/// a cosmetic gap into an app that shows nothing at all.
nonisolated protocol FallbackDecodable: RawRepresentable, Decodable where RawValue == String {
    /// Used when the wire carries a value this build has never heard of.
    static var decodingFallback: Self { get }
}

nonisolated extension FallbackDecodable {
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: raw) ?? Self.decodingFallback
    }
}

// MARK: - Record

nonisolated struct Device: Identifiable, Hashable, Codable, Sendable {
    var id: UUID = UUID()
    var imei: String
    var make: DeviceMake
    var model: DeviceModel
    var catalogModel: String? = nil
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

    // MARK: Identity

    /// Dual-SIM units record a second IMEI. Samsung sheets sometimes put the
    /// serial in that column instead, which is why the two stay separate.
    var imei2: String = ""
    var serialNumber: String = ""

    // MARK: Line assignment

    /// Who is carrying the unit and on which number/SIM. Blank throughout the
    /// Apple sheet; the whole point of the non-Apple sheet.
    var phoneNumber: String = ""
    var iccid: String = ""
    var assignedTo: String = ""
    var isPrimary: Bool = false

    // MARK: Reward claim

    /// Kept apart from `blacklist` and `isNonUS` so that a unit blacklisted
    /// after the fact doesn't lose the record of the claim it was used for.
    var rewardState: RewardState = .free
    var claimedBy: String = ""
    var claimReference: String = ""
    var claimedAt: Date?

    /// Market eligibility. An explicit flag rather than `country != "USA"`,
    /// because a blank country means unrecorded, not foreign.
    var isNonUS: Bool = false

    var discoveredAt: Date?
    var usedAt: Date?
    var billingCycleAt: Date?

    // MARK: Carrier checks

    /// The last verdict from each carrier, keyed by `Carrier.rawValue`.
    ///
    /// A map rather than one set of fields, because a unit's AT&T answer and
    /// its T-Mobile answer are independent facts and checking one must not
    /// erase the other.
    ///
    /// Deliberately separate from `blacklist` and `lock` — those are what this
    /// inventory asserts, these are what a carrier reported on a given day.
    /// Folding them together would let a stale check outrank a human
    /// correction, and lose the ability to say "we checked and it disagreed".
    var byodChecks: [String: CarrierCheckRecord] = [:]

    // MARK: Tracking board

    /// Set while this unit is on the tracking board — somebody is watching its
    /// IMEI and its line.
    ///
    /// Deliberately not a `status` value and not a reward state: those say what
    /// the unit *is*, and this says who is watching it. A claimed unit and a
    /// blacklisted one are both worth tracking, and neither should have to
    /// change what it is to say so.
    ///
    /// `trackedAt` is the flag as well as the timestamp — nil means "not on the
    /// board", which is what taking a unit off restores.
    var trackedAt: Date?
    var trackedBy: String = ""
    var trackingNote: String = ""

    // MARK: Billing

    /// Set while this unit's line is settled for the cycle it is in.
    ///
    /// Asked on the board, because a line is usually watched precisely because
    /// somebody has to pay it — but stored on the unit, so taking it off the
    /// board doesn't erase the fact that its bill was paid.
    var paidAt: Date?
    var paidBy: String = ""

    // MARK: Trash

    /// Set only on a unit in the server's trash. A live record never carries
    /// one; an incremental sync uses it to know which cached units to drop.
    var deletedAt: Date?
    var deletedBy: String = ""

    enum CodingKeys: String, CodingKey {
        case id, imei, make, model, activation, blacklist, storage, color, status
        case catalogModel = "catalog_model"
        case country, carrier, remark, iccid
        case isUsed = "is_used"
        case lock = "lock_state"
        case dateAdded = "date_added"
        case imei2
        case serialNumber = "serial_number"
        case phoneNumber = "phone_number"
        case assignedTo = "assigned_to"
        case isPrimary = "is_primary"
        case rewardState = "reward_state"
        case claimedBy = "claimed_by"
        case claimReference = "claim_reference"
        case claimedAt = "claimed_at"
        case isNonUS = "is_non_us"
        case discoveredAt = "discovered_at"
        case usedAt = "used_at"
        case billingCycleAt = "billing_cycle_at"
        case byodChecks = "byod_checks"
        case trackedAt = "tracked_at"
        case trackedBy = "tracked_by"
        case trackingNote = "tracking_note"
        case paidAt = "paid_at"
        case paidBy = "paid_by"
        case deletedAt = "deleted_at"
        case deletedBy = "deleted_by"
    }

    static func blank() -> Device {
        Device(
            imei: "",
            make: .apple,
            // New intake is the 18 line now.
            model: .iPhone18ProMax,
            activation: .active,
            blacklist: .clean,
            storage: .gb256,
            color: .black,
            country: Catalog.defaultCountry,
            isUsed: false,
            lock: .unlocked,
            status: .notInstalled,
            carrier: "",
            remark: "",
            dateAdded: Date()
        )
    }

    // MARK: Derived

    /// Last 6 of the IMEI — how units get referred to out loud.
    var shortIMEI: String { String(imei.suffix(6)) }

    /// 15-digit IMEIs read far more easily in 2-6-6-1 blocks (TAC / serial / check).
    var formattedIMEI: String {
        guard imei.count == 15 else { return imei }
        let digits = Array(imei)
        return "\(String(digits[0..<2])) \(String(digits[2..<8])) "
             + "\(String(digits[8..<14])) \(digits[14])"
    }

    var formattedIMEI2: String {
        guard imei2.count == 15 else { return imei2 }
        let digits = Array(imei2)
        return "\(String(digits[0..<2])) \(String(digits[2..<8])) "
             + "\(String(digits[8..<14])) \(digits[14])"
    }

    var displayCountry: String {
        country.trimmed.isEmpty ? "Unknown" : country
    }

    var formattedPhoneNumber: String { Phone.formatDisplay(phoneNumber) }
    var formattedICCID: String { Phone.formatICCID(iccid) }

    var isDeleted: Bool { deletedAt != nil }

    /// On the tracking board. The timestamp doubles as the flag, so this spells
    /// it out rather than making every call site know that.
    var isTracked: Bool { trackedAt != nil }

    /// Line settled for the cycle it is in.
    var isPaid: Bool { paidAt != nil }

    var hasLine: Bool { !phoneNumber.trimmed.isEmpty }
    var hasSIM: Bool { !iccid.trimmed.isEmpty }
    var isAssigned: Bool { !assignedTo.trimmed.isEmpty }

    var displayAssignee: String {
        assignedTo.trimmed.isEmpty ? "Unassigned" : assignedTo
    }

    /// Which bucket this unit falls into. Derived, never stored — mirrors
    /// `app/services/availability.py` including the order of the checks.
    ///
    /// Ineligibility wins, so a blacklisted unit can never read as available
    /// however its reward state looks. Deriving it here rather than trusting
    /// the server's copy keeps optimistic local edits honest.
    var availability: Availability {
        if blacklist == .blacklisted { return .blacklisted }
        if isNonUS { return .nonUS }
        if rewardState == .claimed { return .claimed }
        if rewardState == .reserved { return .reserved }
        return .free
    }

    /// Whether this unit can still be claimed against.
    var isAvailable: Bool { availability == .free }

    /// This unit's last verdict from one carrier, if it has ever been checked.
    func check(from carrier: Carrier) -> CarrierCheckRecord? {
        byodChecks[carrier.rawValue]
    }

    /// Carriers that have answered about this unit, in a stable order.
    var checkedCarriers: [Carrier] {
        Carrier.allCases.filter { byodChecks[$0.rawValue] != nil }
    }

    /// Identity of the claim this unit belongs to, or nil when it is free.
    /// A person can hold more than one claim, so the reference is part of it.
    var claimKey: ClaimKey? {
        guard rewardState != .free else { return nil }
        let holder = claimedBy.trimmed
        let reference = claimReference.trimmed
        if holder.isEmpty && reference.isEmpty {
            // Reserved but attributed to nobody — surfaced as its own group so
            // it can't quietly sit outside every total.
            return ClaimKey(claimedBy: "Unattributed", claimReference: "")
        }
        return ClaimKey(claimedBy: holder, claimReference: reference)
    }

    var modelDisplayName: String { model == .other ? (catalogModel ?? model.displayName) : model.displayName }

    /// Body for POST/PATCH. The server owns id and the computed fields.
    var writePayload: [String: Any] {
        var payload: [String: Any] = [
            "imei": imei,
            "make": make.rawValue,
            "model": model.rawValue,
            "catalog_model": (catalogModel as Any?) ?? NSNull(),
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
            "date_added": Self.wireDate.string(from: dateAdded),
            "imei2": imei2,
            "serial_number": serialNumber,
            "phone_number": phoneNumber,
            "iccid": iccid,
            "assigned_to": assignedTo,
            "is_primary": isPrimary,
            "reward_state": rewardState.rawValue,
            "claimed_by": claimedBy,
            "claim_reference": claimReference,
            "is_non_us": isNonUS,
            "byod_checks": byodChecks.mapValues(\.payload),
        ]

        // Tracking and payment are deliberately absent. The server owns both
        // through /devices/tracking and /devices/paid, which record who moved
        // a unit and write their own audit events; letting an ordinary edit
        // carry them would let a stale form silently clear the board.
        //
        // Optional timestamps are omitted rather than sent as null: the PATCH
        // body drops nulls server-side, so sending one would be a no-op that
        // reads like an intentional clear.
        if let claimedAt { payload["claimed_at"] = Self.wireDate.string(from: claimedAt) }
        if let discoveredAt { payload["discovered_at"] = Self.wireDate.string(from: discoveredAt) }
        if let usedAt { payload["used_at"] = Self.wireDate.string(from: usedAt) }
        if let billingCycleAt {
            payload["billing_cycle_at"] = Self.wireDate.string(from: billingCycleAt)
        }

        return payload
    }

    private static let wireDate = ISO8601DateFormatter()
}

// MARK: - Decoding

// In an extension, not the main declaration: defining an initializer in the
// body of a struct suppresses the memberwise `init`, which every call site
// that builds a Device by hand depends on.
nonisolated extension Device {
    /// Decodes with every field added after 1.1 treated as optional.
    ///
    /// Two callers depend on this. The disk cache written by an older build has
    /// none of these keys, and the synthesized decoder would reject the whole
    /// file — silently, because `Persistence` swallows the error — costing the
    /// user their offline inventory on upgrade. A server predating a field
    /// would fail the same way. Absent means "not recorded", which is exactly
    /// what the defaults say.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        // Fields that have always existed stay required: a record with no IMEI
        // is broken, not merely old.
        id = try container.decode(UUID.self, forKey: .id)
        imei = try container.decode(String.self, forKey: .imei)
        model = try container.decode(DeviceModel.self, forKey: .model)
        catalogModel = try container.decodeIfPresent(String.self, forKey: .catalogModel)
        activation = try container.decode(Activation.self, forKey: .activation)
        blacklist = try container.decode(BlacklistState.self, forKey: .blacklist)
        storage = try container.decode(StorageTier.self, forKey: .storage)
        color = try container.decode(DeviceColor.self, forKey: .color)
        country = try container.decode(String.self, forKey: .country)
        isUsed = try container.decode(Bool.self, forKey: .isUsed)
        lock = try container.decode(LockState.self, forKey: .lock)
        status = try container.decode(DeviceStatus.self, forKey: .status)
        carrier = try container.decode(String.self, forKey: .carrier)
        remark = try container.decode(String.self, forKey: .remark)
        dateAdded = try container.decode(Date.self, forKey: .dateAdded)

        // Falls back to the model's own manufacturer, which is what a record
        // written before `make` existed effectively meant.
        make = try container.decodeIfPresent(DeviceMake.self, forKey: .make) ?? model.make

        imei2 = try container.decodeIfPresent(String.self, forKey: .imei2) ?? ""
        serialNumber = try container.decodeIfPresent(String.self, forKey: .serialNumber) ?? ""
        phoneNumber = try container.decodeIfPresent(String.self, forKey: .phoneNumber) ?? ""
        iccid = try container.decodeIfPresent(String.self, forKey: .iccid) ?? ""
        assignedTo = try container.decodeIfPresent(String.self, forKey: .assignedTo) ?? ""
        isPrimary = try container.decodeIfPresent(Bool.self, forKey: .isPrimary) ?? false

        rewardState = try container.decodeIfPresent(RewardState.self, forKey: .rewardState) ?? .free
        claimedBy = try container.decodeIfPresent(String.self, forKey: .claimedBy) ?? ""
        claimReference = try container.decodeIfPresent(String.self, forKey: .claimReference) ?? ""
        claimedAt = try container.decodeIfPresent(Date.self, forKey: .claimedAt)
        isNonUS = try container.decodeIfPresent(Bool.self, forKey: .isNonUS) ?? false

        discoveredAt = try container.decodeIfPresent(Date.self, forKey: .discoveredAt)
        usedAt = try container.decodeIfPresent(Date.self, forKey: .usedAt)
        billingCycleAt = try container.decodeIfPresent(Date.self, forKey: .billingCycleAt)

        byodChecks = try container.decodeIfPresent(
            [String: CarrierCheckRecord].self, forKey: .byodChecks
        ) ?? [:]

        trackedAt = try container.decodeIfPresent(Date.self, forKey: .trackedAt)
        trackedBy = try container.decodeIfPresent(String.self, forKey: .trackedBy) ?? ""
        trackingNote = try container.decodeIfPresent(String.self, forKey: .trackingNote) ?? ""

        paidAt = try container.decodeIfPresent(Date.self, forKey: .paidAt)
        paidBy = try container.decodeIfPresent(String.self, forKey: .paidBy) ?? ""

        deletedAt = try container.decodeIfPresent(Date.self, forKey: .deletedAt)
        deletedBy = try container.decodeIfPresent(String.self, forKey: .deletedBy) ?? ""
    }
}

// MARK: - Claim identity

/// Identifies one person's reward claim. A person can hold more than one, so
/// the reference is part of the identity.
nonisolated struct ClaimKey: Hashable, Sendable {
    let claimedBy: String
    let claimReference: String

    var displayName: String {
        claimReference.isEmpty ? claimedBy : "\(claimedBy) · \(claimReference)"
    }
}

/// How many units a single reward claim normally consumes. Not enforced — a
/// group that misses it is reported, because both a short group and an
/// oversized one mean something needs looking at.
nonisolated let claimGroupSize = 4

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

// MARK: - Make

/// Manufacturer. Stored alongside the model rather than derived from it: the
/// inventory now carries units whose model text is only ever "other", and a
/// Samsung "other" and an Apple "other" are not the same thing to count.
nonisolated enum DeviceMake: String, Codable, CaseIterable, Hashable, DeviceFacet, Sendable,
                             FallbackDecodable {
    case apple = "apple"
    case samsung = "samsung"
    case google = "google"
    case motorola = "motorola"
    case other = "other"

    static var decodingFallback: DeviceMake { .other }

    var displayName: String {
        switch self {
        case .apple: "Apple"
        case .samsung: "Samsung"
        case .google: "Google"
        case .motorola: "Motorola"
        case .other: "Other"
        }
    }

    var symbol: String {
        switch self {
        case .apple: "apple.logo"
        case .samsung, .google, .motorola: "candybarphone"
        case .other: "questionmark.square.dashed"
        }
    }

    var tint: Color {
        switch self {
        case .apple: Theme.accent
        case .samsung: Color(red: 0.05, green: 0.28, blue: 0.63)
        case .google: Color(red: 0.92, green: 0.34, blue: 0.24)
        case .motorola: Color(red: 0.35, green: 0.55, blue: 0.85)
        case .other: .secondary
        }
    }

    var isApple: Bool { self == .apple }

    static func parse(_ raw: String) -> DeviceMake {
        let squashed = raw.trimmed.lowercased().replacingOccurrences(of: " ", with: "")
        if let exact = DeviceMake(rawValue: squashed) { return exact }
        if squashed.contains("apple") || squashed.contains("iphone") || squashed.contains("ipad") {
            return .apple
        }
        if squashed.contains("samsung") || squashed.contains("galaxy") { return .samsung }
        if squashed.contains("google") || squashed.contains("pixel") { return .google }
        if squashed.contains("motorola") || squashed.contains("moto") { return .motorola }
        return .other
    }
}

// MARK: - Model

nonisolated enum DeviceModel: String, Codable, CaseIterable, Hashable, DeviceFacet, Sendable,
                              FallbackDecodable {
    // Newest Apple first — `allCases` is the order every picker draws in.
    case iPhone18ProMax = "iphone_18_pro_max"
    case iPhone18Pro    = "iphone_18_pro"
    /// Apple's foldable. Not "fold" in the slug: that word routes a sheet row
    /// to the Galaxy Z Fold in `parse`, and the two must never collide.
    case iPhoneDuo      = "iphone_duo"
    case iPhone17ProMax = "iphone_17_pro_max"
    case iPhone17Pro    = "iphone_17_pro"
    case iPhone17Air    = "iphone_17_air"
    case iPadProM5      = "ipad_pro_m5"
    case iPadPro11M5    = "ipad_pro_11_m5"
    // Newest Galaxy first: the S26 line is what is being taken in now, and
    // `allCases` is the order every picker and chart section is drawn in.
    case galaxyS26Ultra    = "galaxy_s26_ultra"
    case galaxyS26Plus     = "galaxy_s26_plus"
    case galaxyS26         = "galaxy_s26"
    case galaxyS26FE       = "galaxy_s26_fe"
    case galaxyZFold8Ultra = "galaxy_z_fold8_ultra"
    case galaxyZFold8      = "galaxy_z_fold8"
    case galaxyZFlip8      = "galaxy_z_flip8"
    case galaxyS25Ultra    = "galaxy_s25_ultra"
    case galaxyS25Edge     = "galaxy_s25_edge"
    case galaxyS25Plus     = "galaxy_s25_plus"
    case galaxyS25         = "galaxy_s25"
    case galaxyS25FE       = "galaxy_s25_fe"
    case galaxyZFold7      = "galaxy_z_fold7"
    case galaxyZFlip7      = "galaxy_z_flip7"
    case galaxyZFlip7FE    = "galaxy_z_flip7_fe"
    // Generation not recorded — kept for older rows and sheets that only say "Fold".
    case galaxyZFold       = "galaxy_z_fold"
    case galaxyZFlip       = "galaxy_z_flip"
    case pixel10Pro     = "pixel_10_pro"
    case pixel10        = "pixel_10"
    case other          = "other"

    static var decodingFallback: DeviceModel { .other }

    var displayName: String {
        switch self {
        case .iPhone18ProMax: "iPhone 18 Pro Max"
        case .iPhone18Pro:    "iPhone 18 Pro"
        case .iPhoneDuo:      "iPhone Duo"
        case .iPhone17ProMax: "iPhone 17 Pro Max"
        case .iPhone17Pro:    "iPhone 17 Pro"
        case .iPhone17Air:    "iPhone Air"
        case .iPadProM5:      "iPad Pro 13″ M5"
        case .iPadPro11M5:    "iPad Pro 11″ M5"
        case .galaxyS26Ultra: "Galaxy S26 Ultra"
        case .galaxyS26Plus: "Galaxy S26+"
        case .galaxyS26: "Galaxy S26"
        case .galaxyS26FE: "Galaxy S26 FE"
        case .galaxyZFold8Ultra: "Galaxy Z Fold8 Ultra"
        case .galaxyZFold8: "Galaxy Z Fold8"
        case .galaxyZFlip8: "Galaxy Z Flip8"
        case .galaxyS25Ultra: "Galaxy S25 Ultra"
        case .galaxyS25Edge: "Galaxy S25 Edge"
        case .galaxyS25Plus: "Galaxy S25+"
        case .galaxyS25: "Galaxy S25"
        case .galaxyS25FE: "Galaxy S25 FE"
        case .galaxyZFold7: "Galaxy Z Fold7"
        case .galaxyZFlip7: "Galaxy Z Flip7"
        case .galaxyZFlip7FE: "Galaxy Z Flip7 FE"
        case .galaxyZFold: "Galaxy Z Fold"
        case .galaxyZFlip: "Galaxy Z Flip"
        case .pixel10Pro:     "Pixel 10 Pro"
        case .pixel10:        "Pixel 10"
        case .other:          "Other"
        }
    }

    var shortName: String {
        switch self {
        case .iPhone18ProMax: "18 PM"
        case .iPhone18Pro:    "18 Pro"
        case .iPhoneDuo:      "Duo"
        case .iPhone17ProMax: "17 PM"
        case .iPhone17Pro:    "17 Pro"
        case .iPhone17Air:    "Air"
        case .iPadProM5:      "iPad Pro"
        case .iPadPro11M5:    "iPad 11″"
        case .galaxyS26Ultra: "S26 Ultra"
        case .galaxyS26Plus: "S26+"
        case .galaxyS26: "S26"
        case .galaxyS26FE: "S26 FE"
        case .galaxyZFold8Ultra: "Fold8 Ultra"
        case .galaxyZFold8: "Fold8"
        case .galaxyZFlip8: "Flip8"
        case .galaxyS25Ultra: "S25 Ultra"
        case .galaxyS25Edge: "S25 Edge"
        case .galaxyS25Plus: "S25+"
        case .galaxyS25: "S25"
        case .galaxyS25FE: "S25 FE"
        case .galaxyZFold7: "Fold7"
        case .galaxyZFlip7: "Flip7"
        case .galaxyZFlip7FE: "Flip7 FE"
        case .galaxyZFold: "Z Fold"
        case .galaxyZFlip: "Z Flip"
        case .pixel10Pro:     "P10 Pro"
        case .pixel10:        "P10"
        case .other:          "Other"
        }
    }

    var symbol: String {
        if isTablet { return "ipad.landscape" }
        if isFoldable { return "iphone.gen1.badge.plus" }
        return make.isApple ? "iphone.gen3" : "candybarphone"
    }

    var isTablet: Bool { self == .iPadProM5 || self == .iPadPro11M5 }
    var isFoldable: Bool {
        switch self {
        case .iPhoneDuo, .galaxyZFold, .galaxyZFlip, .galaxyZFold7, .galaxyZFlip7, .galaxyZFlip7FE,
             .galaxyZFold8, .galaxyZFold8Ultra, .galaxyZFlip8: true
        default: false
        }
    }

    var tint: Color { isTablet ? .teal : make.tint }

    /// The manufacturer this model belongs to. Only a default —
    /// `Device.make` is what counts, because `other` covers every maker.
    var make: DeviceMake {
        switch self {
        case .iPhone18ProMax, .iPhone18Pro, .iPhoneDuo: .apple
        case .iPhone17ProMax, .iPhone17Pro, .iPhone17Air, .iPadProM5, .iPadPro11M5: .apple
        case .galaxyS26Ultra, .galaxyS26Plus, .galaxyS26, .galaxyS26FE,
             .galaxyZFold8Ultra, .galaxyZFold8, .galaxyZFlip8: .samsung
        case .galaxyS25Ultra, .galaxyS25Edge, .galaxyS25Plus, .galaxyS25, .galaxyS25FE,
             .galaxyZFold7, .galaxyZFlip7, .galaxyZFlip7FE, .galaxyZFold, .galaxyZFlip: .samsung
        case .pixel10Pro, .pixel10: .google
        case .other: .other
        }
    }

    /// Whether the Apple-specific finish vocabulary applies.
    var usesAppleFinishes: Bool { make.isApple }

    // MARK: Catalogue
    //
    // Which finishes and capacities each model actually ships in. Mirrors
    // `MODEL_FINISHES` / `MODEL_STORAGE` in the API and `enums.ts` on the web.
    // Advisory: a record already holding something else keeps it.

    private static let legacyAppleFinishes: [DeviceColor] = [.blue, .orange, .silver, .spaceBlack]
    private static let s26Finishes: [DeviceColor] = [.cobaltViolet, .skyBlue, .black, .white, .silverShadow, .pinkGold]
    private static let s25Finishes: [DeviceColor] = [.navy, .icyblue, .mint, .silverShadow, .blueblack, .coralRed, .pinkGold]
    private static let topLineStorage: [StorageTier] = [.gb256, .gb512, .tb1, .tb2]

    /// Finishes this model ships in; every recorded finish when uncatalogued.
    var finishes: [DeviceColor] {
        switch self {
        case .iPhone18ProMax, .iPhone18Pro: [.black, .silver, .glacier, .burgundy]
        case .iPhoneDuo: [.starWhite, .nightSky]
        case .iPhone17ProMax, .iPhone17Pro, .iPhone17Air, .iPadProM5, .iPadPro11M5:
            Self.legacyAppleFinishes
        // Samsung — Samsung.com-exclusive colours included.
        case .galaxyS26Ultra, .galaxyS26Plus, .galaxyS26: Self.s26Finishes
        case .galaxyS26FE: [.blueberry, .graphite, .pistachio]
        case .galaxyZFold8Ultra: [.graphite, .cream, .violetShadow, .greenShadow]
        case .galaxyZFold8: [.graphite, .cream, .lavender, .pistachio]
        case .galaxyZFlip8: [.graphite, .cream, .pink, .mint]
        case .galaxyS25Ultra:
            [.titaniumSilverblue, .titaniumBlack, .titaniumGray, .titaniumWhitesilver, .jadegreen, .jetblack, .pinkGold]
        case .galaxyS25Edge: [.titaniumSilver, .titaniumIcyblue, .titaniumJetblack]
        case .galaxyS25Plus, .galaxyS25: Self.s25Finishes
        case .galaxyS25FE: [.icyblue, .jetblack, .navy, .white]
        case .galaxyZFold7: [.jetblack, .blueShadow, .silverShadow, .mint]
        case .galaxyZFlip7: [.jetblack, .blueShadow, .coralRed, .mint]
        case .galaxyZFlip7FE: [.black, .white]
        default: DeviceColor.allCases.filter { $0 != .unknown && $0 != .titanium }
        }
    }

    /// Whether a finish is worth recording: every Apple model, and every model
    /// with a catalogued palette (the current Samsung lines). Mirrors
    /// `recordsFinish` on the web and `records_finish` in the API.
    var recordsFinish: Bool {
        if make.isApple { return true }
        return switch self {
        case .galaxyS26Ultra, .galaxyS26Plus, .galaxyS26, .galaxyS26FE, .galaxyZFold8Ultra,
             .galaxyZFold8, .galaxyZFlip8, .galaxyS25Ultra, .galaxyS25Edge, .galaxyS25Plus,
             .galaxyS25, .galaxyS25FE, .galaxyZFold7, .galaxyZFlip7, .galaxyZFlip7FE: true
        default: false
        }
    }

    /// Capacities this model ships in — 256 GB is the floor on the 2026 line.
    var storageTiers: [StorageTier] {
        switch self {
        case .iPhone18ProMax, .iPhone18Pro, .iPhoneDuo: Self.topLineStorage
        case .galaxyS26Ultra, .galaxyZFold8Ultra, .galaxyZFold8, .galaxyS25Ultra, .galaxyZFold7:
            [.gb256, .gb512, .tb1]
        case .galaxyS26Plus, .galaxyS26, .galaxyZFlip8, .galaxyS25Edge, .galaxyS25Plus, .galaxyZFlip7:
            [.gb256, .gb512]
        case .galaxyS26FE, .galaxyS25, .galaxyZFlip7FE: [.gb128, .gb256]
        case .galaxyS25FE: [.gb128, .gb256, .gb512]
        default: StorageTier.allCases.filter { $0 != .unknown }
        }
    }

    /// The finish to keep when a record moves to this model. A finish it
    /// doesn't ship in moves to its first one — except Black and Space Black,
    /// the same colour under two generations' names, which swap.
    func fitting(_ color: DeviceColor) -> DeviceColor {
        // No palette for this model (Pixel, Motorola, generation-less Fold):
        // record no finish rather than guess one.
        guard recordsFinish else { return .unknown }
        guard color != .unknown, !finishes.contains(color) else { return color }
        // "Black" means whichever black the model ships in, when there is one.
        let blacks = finishes.filter(\.isBlack)
        if color.isBlack, blacks.count == 1 { return blacks[0] }
        return finishes.first ?? .unknown
    }

    func fitting(_ storage: StorageTier) -> StorageTier {
        guard storage != .unknown, !storageTiers.contains(storage) else { return storage }
        return storageTiers.first ?? storage
    }

    /// Normalizes the shorthand used in the source spreadsheets.
    ///
    /// Non-Apple is checked first: the Apple branches match on loose
    /// substrings ("air", "pro") that also occur in other makers' names.
    static func parse(_ raw: String) -> DeviceModel {
        let cleaned = raw.trimmed.lowercased()
        let squashed = cleaned
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "")

        if let exact = DeviceModel(rawValue: cleaned.replacingOccurrences(of: " ", with: "_")) {
            return exact
        }

        // The Duo is claimed before "fold" sends anything foldable to Samsung.
        // Not a bare "duo" substring: Samsung sells dual-SIM units as "DUOS".
        if squashed.contains("iphoneduo") || squashed.contains("iphonefold") || squashed == "duo" {
            return .iPhoneDuo
        }
        // Foldables, most specific first so "Fold8 Ultra" isn't read as a Fold8.
        if squashed.contains("fold") {
            if squashed.contains("fold8") { return squashed.contains("ultra") ? .galaxyZFold8Ultra : .galaxyZFold8 }
            if squashed.contains("fold7") { return .galaxyZFold7 }
            return .galaxyZFold
        }
        if squashed.contains("flip") {
            if squashed.contains("flip8") { return .galaxyZFlip8 }
            if squashed.contains("flip7") { return squashed.contains("flip7fe") ? .galaxyZFlip7FE : .galaxyZFlip7 }
            return .galaxyZFlip
        }
        if squashed.contains("pixel10pro") { return .pixel10Pro }
        if squashed.contains("pixel10") { return .pixel10 }
        if squashed.contains("s26") {
            // Ultra and Plus before the base model so they aren't swallowed.
            if squashed.contains("ultra") { return .galaxyS26Ultra }
            if squashed.contains("plus") || cleaned.contains("+") { return .galaxyS26Plus }
            if squashed.contains("s26fe") { return .galaxyS26FE }
            return .galaxyS26
        }
        if squashed.contains("s25") {
            if squashed.contains("ultra") { return .galaxyS25Ultra }
            if squashed.contains("edge") { return .galaxyS25Edge }
            if squashed.contains("plus") || cleaned.contains("+") { return .galaxyS25Plus }
            if squashed.contains("s25fe") { return .galaxyS25FE }
            return .galaxyS25
        }

        if squashed.contains("ipadpro11") { return .iPadPro11M5 }
        if squashed.contains("ipadpro") { return .iPadProM5 }
        if squashed.contains("air") { return .iPhone17Air }
        if ["18pm", "18promax", "iphone18promax"].contains(squashed) { return .iPhone18ProMax }
        if ["18p", "18pro", "iphone18pro"].contains(squashed) { return .iPhone18Pro }
        if ["17pm", "17promax", "iphone17promax"].contains(squashed) { return .iPhone17ProMax }
        if ["17p", "17pro", "iphone17pro"].contains(squashed) { return .iPhone17Pro }
        return .other
    }
}

// MARK: - Activation

nonisolated enum Activation: String, Codable, CaseIterable, Hashable, DeviceFacet, Sendable,
                             FallbackDecodable {
    case active = "active"
    case nonActive = "non_active"

    static var decodingFallback: Activation { .active }

    var displayName: String { self == .active ? "Active" : "Non-Active" }
    var symbol: String { self == .active ? "checkmark.seal.fill" : "moon.zzz.fill" }
    var tint: Color { self == .active ? .mint : .secondary }

    static func parse(_ raw: String) -> Activation {
        raw.trimmed.lowercased().hasPrefix("non") ? .nonActive : .active
    }
}

// MARK: - Blacklist

nonisolated enum BlacklistState: String, Codable, CaseIterable, Hashable, DeviceFacet, Sendable,
                                 FallbackDecodable {
    case clean = "clean"
    case blacklisted = "blacklisted"
    /// An IMEI-check verdict in its own right: the unit was claimed on a prior
    /// insurance or carrier account. Not blacklisted today, but not clean.
    case previouslyClaimed = "previously_claimed"
    case unknown = "unknown"

    static var decodingFallback: BlacklistState { .unknown }

    var displayName: String {
        switch self {
        case .clean: "Clean"
        case .blacklisted: "Blacklisted"
        case .previouslyClaimed: "Previously Claimed"
        case .unknown: "Unverified"
        }
    }

    var symbol: String {
        switch self {
        case .clean: "checkmark.shield.fill"
        case .blacklisted: "exclamationmark.octagon.fill"
        case .previouslyClaimed: "clock.badge.exclamationmark.fill"
        case .unknown: "questionmark.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .clean: .green
        case .blacklisted: .red
        case .previouslyClaimed: .orange
        case .unknown: .orange
        }
    }

    static func parse(_ raw: String) -> BlacklistState {
        let squashed = raw.trimmed.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "")
        if squashed.contains("blacklist") { return .blacklisted }
        if squashed.contains("claim") { return .previouslyClaimed }
        if squashed == "clean" { return .clean }
        return .unknown
    }
}

// MARK: - Storage

nonisolated enum StorageTier: String, Codable, CaseIterable, Hashable, DeviceFacet, Sendable,
                              FallbackDecodable {
    case gb128 = "gb_128"
    case gb256 = "gb_256"
    case gb512 = "gb_512"
    case tb1   = "tb_1"
    case tb2   = "tb_2"
    /// Recorded rather than guessed: half the non-Apple sheet leaves capacity
    /// blank, and silently calling those 256 GB invents inventory.
    case unknown = "unknown"

    static var decodingFallback: StorageTier { .unknown }

    var displayName: String {
        switch self {
        case .gb128: "128 GB"
        case .gb256: "256 GB"
        case .gb512: "512 GB"
        case .tb1: "1 TB"
        case .tb2: "2 TB"
        case .unknown: "Unknown"
        }
    }

    /// Sorts by capacity rather than alphabetically. Unknown sorts first at 0 —
    /// it is an absence, not a small drive.
    var gigabytes: Int {
        switch self {
        case .unknown: 0
        case .gb128: 128
        case .gb256: 256
        case .gb512: 512
        case .tb1: 1024
        case .tb2: 2048
        }
    }

    var symbol: String { self == .unknown ? "questionmark.folder.fill" : "internaldrive.fill" }
    var tint: Color { self == .unknown ? .secondary : .indigo }

    static func parse(_ raw: String) -> StorageTier {
        switch raw.trimmed.lowercased().replacingOccurrences(of: " ", with: "") {
        case "128gb": .gb128
        case "256gb": .gb256
        case "512gb": .gb512
        case "1tb", "1024gb": .tb1
        case "2tb": .tb2
        default: .unknown
        }
    }
}

// MARK: - Colour

nonisolated enum DeviceColor: String, Codable, CaseIterable, Hashable, DeviceFacet, Sendable,
                              FallbackDecodable {
    case blue = "blue"
    case orange = "orange"
    case silver = "silver"
    case spaceBlack = "space_black"
    case titanium = "titanium"
    // iPhone 18 Pro / Pro Max. Black is its own finish, not Space Black under
    // another name: a count by finish should say which generation it is.
    case black = "black"
    case glacier = "glacier"
    case burgundy = "burgundy"
    // iPhone Duo.
    case starWhite = "star_white"
    case nightSky = "night_sky"
    // Samsung Galaxy — S25/S26 series and the 7th/8th-generation foldables.
    case white = "white"
    case cobaltViolet = "cobalt_violet"
    case skyBlue = "sky_blue"
    case silverShadow = "silver_shadow"
    case pinkGold = "pink_gold"
    case blueberry = "blueberry"
    case graphite = "graphite"
    case pistachio = "pistachio"
    case cream = "cream"
    case violetShadow = "violet_shadow"
    case greenShadow = "green_shadow"
    case lavender = "lavender"
    case pink = "pink"
    case mint = "mint"
    case jetblack = "jetblack"
    case blueShadow = "blue_shadow"
    case coralRed = "coral_red"
    case icyblue = "icyblue"
    case navy = "navy"
    case blueblack = "blueblack"
    case titaniumSilver = "titanium_silver"
    case titaniumIcyblue = "titanium_icyblue"
    case titaniumJetblack = "titanium_jetblack"
    case titaniumSilverblue = "titanium_silverblue"
    case titaniumBlack = "titanium_black"
    case titaniumGray = "titanium_gray"
    case titaniumWhitesilver = "titanium_whitesilver"
    case jadegreen = "jadegreen"
    /// Non-Apple sheets don't record a finish at all, so "not stated" has to be
    /// representable. Guessing here would show up as a real count.
    case unknown = "unknown"

    static var decodingFallback: DeviceColor { .unknown }

    var displayName: String {
        switch self {
        case .blue: "Deep Blue"
        case .orange: "Cosmic Orange"
        case .silver: "Silver"
        case .spaceBlack: "Space Black"
        case .titanium: "Titanium"
        case .black: "Black"
        case .glacier: "Glacier"
        case .burgundy: "Burgundy"
        case .starWhite: "Star White"
        case .nightSky: "Night Sky"
        case .white: "White"
        case .cobaltViolet: "Cobalt Violet"
        case .skyBlue: "Sky Blue"
        case .silverShadow: "Silver Shadow"
        case .pinkGold: "Pink Gold"
        case .blueberry: "Blueberry"
        case .graphite: "Graphite"
        case .pistachio: "Pistachio"
        case .cream: "Cream"
        case .violetShadow: "Violet Shadow"
        case .greenShadow: "Green Shadow"
        case .lavender: "Lavender"
        case .pink: "Pink"
        case .mint: "Mint"
        case .jetblack: "Jetblack"
        case .blueShadow: "Blue Shadow"
        case .coralRed: "Coral Red"
        case .icyblue: "Icyblue"
        case .navy: "Navy"
        case .blueblack: "Blueblack"
        case .titaniumSilver: "Titanium Silver"
        case .titaniumIcyblue: "Titanium Icyblue"
        case .titaniumJetblack: "Titanium Jetblack"
        case .titaniumSilverblue: "Titanium Silverblue"
        case .titaniumBlack: "Titanium Black"
        case .titaniumGray: "Titanium Gray"
        case .titaniumWhitesilver: "Titanium Whitesilver"
        case .jadegreen: "Jadegreen"
        case .unknown: "Unknown"
        }
    }

    var symbol: String { self == .unknown ? "paintpalette" : "paintpalette.fill" }

    /// Steel rather than true silver — a near-white swatch disappears against
    /// a light card.
    var tint: Color {
        switch self {
        case .blue: Color(red: 0.16, green: 0.30, blue: 0.53)
        case .orange: Color(red: 0.94, green: 0.47, blue: 0.16)
        case .silver: Color(red: 0.58, green: 0.62, blue: 0.68)
        case .spaceBlack: Color(red: 0.17, green: 0.17, blue: 0.19)
        case .titanium: Color(red: 0.72, green: 0.70, blue: 0.66)
        case .black: Color(red: 0.11, green: 0.11, blue: 0.12)
        case .glacier: Color(red: 0.73, green: 0.81, blue: 0.87)
        case .burgundy: Color(red: 0.37, green: 0.12, blue: 0.17)
        // Warm off-white rather than pure white, for the same reason silver
        // is steel: a white swatch vanishes on a light card.
        case .starWhite: Color(red: 0.88, green: 0.87, blue: 0.83)
        case .nightSky: Color(red: 0.14, green: 0.17, blue: 0.25)
        case .white: Color(red: 0.95, green: 0.95, blue: 0.94)
        case .cobaltViolet: Color(red: 0.29, green: 0.25, blue: 0.56)
        case .skyBlue: Color(red: 0.56, green: 0.72, blue: 0.87)
        case .silverShadow: Color(red: 0.65, green: 0.67, blue: 0.69)
        case .pinkGold: Color(red: 0.88, green: 0.7, blue: 0.64)
        case .blueberry: Color(red: 0.23, green: 0.25, blue: 0.47)
        case .graphite: Color(red: 0.24, green: 0.24, blue: 0.25)
        case .pistachio: Color(red: 0.73, green: 0.79, blue: 0.6)
        case .cream: Color(red: 0.93, green: 0.89, blue: 0.81)
        case .violetShadow: Color(red: 0.44, green: 0.39, blue: 0.53)
        case .greenShadow: Color(red: 0.36, green: 0.45, blue: 0.38)
        case .lavender: Color(red: 0.73, green: 0.66, blue: 0.84)
        case .pink: Color(red: 0.91, green: 0.66, blue: 0.73)
        case .mint: Color(red: 0.66, green: 0.85, blue: 0.75)
        case .jetblack: Color(red: 0.09, green: 0.1, blue: 0.11)
        case .blueShadow: Color(red: 0.24, green: 0.33, blue: 0.45)
        case .coralRed: Color(red: 0.85, green: 0.35, blue: 0.31)
        case .icyblue: Color(red: 0.66, green: 0.78, blue: 0.87)
        case .navy: Color(red: 0.14, green: 0.19, blue: 0.31)
        case .blueblack: Color(red: 0.12, green: 0.15, blue: 0.2)
        case .titaniumSilver: Color(red: 0.7, green: 0.71, blue: 0.72)
        case .titaniumIcyblue: Color(red: 0.65, green: 0.74, blue: 0.8)
        case .titaniumJetblack: Color(red: 0.13, green: 0.14, blue: 0.15)
        case .titaniumSilverblue: Color(red: 0.55, green: 0.62, blue: 0.7)
        case .titaniumBlack: Color(red: 0.16, green: 0.17, blue: 0.18)
        case .titaniumGray: Color(red: 0.48, green: 0.49, blue: 0.5)
        case .titaniumWhitesilver: Color(red: 0.87, green: 0.87, blue: 0.88)
        case .jadegreen: Color(red: 0.44, green: 0.61, blue: 0.54)
        case .unknown: Color.secondary
        }
    }

    /// The source sheet writes Space Black as both "SBLK" and "Space Black".
    /// A bare "black" is ambiguous until the model is known — pass `model` and
    /// it resolves to the 18-series Black or the 17's Space Black.
    static func parse(_ raw: String, model: DeviceModel? = nil) -> DeviceColor {
        let parsed = parseIgnoringModel(raw)
        // Only ever relabels within the black family, and only when the model
        // ships in exactly one black; never invents a finish.
        guard let model, parsed.isBlack, model.recordsFinish, !model.finishes.contains(parsed) else {
            return parsed
        }
        let blacks = model.finishes.filter(\.isBlack)
        return blacks.count == 1 ? blacks[0] : parsed
    }

    /// Every maker's black — what a bare "black" on a sheet could mean.
    var isBlack: Bool {
        [.black, .spaceBlack, .jetblack, .titaniumBlack, .titaniumJetblack].contains(self)
    }

    private static func parseIgnoringModel(_ raw: String) -> DeviceColor {
        let cleaned = raw.trimmed.lowercased()
        let squashed = cleaned.replacingOccurrences(of: " ", with: "")
        switch cleaned {
        case "sblk", "space black", "spaceblack", "black": return .spaceBlack
        default: break
        }
        // Multi-word Samsung names, matched whole before the loose rules below
        // read "Titanium Silverblue" as Titanium or "Silver Shadow" as Silver.
        let bare = squashed.replacingOccurrences(of: "-", with: "").replacingOccurrences(of: "_", with: "")
        if let exact = DeviceColor.allCases.first(where: {
            $0.rawValue.replacingOccurrences(of: "_", with: "") == bare
        }) {
            return exact
        }
        if cleaned.contains("glacier") { return .glacier }
        if cleaned.contains("burgundy") { return .burgundy }
        // Some early coverage printed the Duo's white as "Sky White".
        if squashed == "starwhite" || squashed == "skywhite" { return .starWhite }
        if squashed == "nightsky" { return .nightSky }
        if cleaned.contains("titanium") { return .titanium }
        if cleaned.contains("orange") { return .orange }
        if cleaned.contains("silver") || cleaned.contains("gray") || cleaned.contains("grey") {
            return .silver
        }
        if cleaned.contains("blue") { return .blue }
        return .unknown
    }
}

// MARK: - Lock

nonisolated enum LockState: String, Codable, CaseIterable, Hashable, DeviceFacet, Sendable,
                            FallbackDecodable {
    case unlocked = "unlocked"
    case locked = "locked"

    static var decodingFallback: LockState { .unlocked }

    var displayName: String { self == .locked ? "Locked" : "Unlocked" }
    var symbol: String { self == .locked ? "lock.fill" : "lock.open.fill" }
    var tint: Color { self == .locked ? .orange : .green }

    static func parse(_ raw: String) -> LockState {
        raw.trimmed.lowercased() == "locked" ? .locked : .unlocked
    }
}

// MARK: - Reward state

/// Where a unit stands in the reward-claim process.
///
/// Deliberately independent of `blacklist` and `isNonUS`: a unit can be
/// blacklisted *after* its reward was claimed, and collapsing that into one
/// overloaded status field would make the claim un-auditable.
nonisolated enum RewardState: String, Codable, CaseIterable, Hashable, DeviceFacet, Sendable,
                              FallbackDecodable {
    case free = "free"
    case reserved = "reserved"
    case claimed = "claimed"

    static var decodingFallback: RewardState { .free }

    var displayName: String {
        switch self {
        case .free: "Free"
        case .reserved: "Reserved"
        case .claimed: "Claimed"
        }
    }

    var symbol: String {
        switch self {
        case .free: "circle.dashed"
        case .reserved: "bookmark.fill"
        case .claimed: "checkmark.seal.fill"
        }
    }

    var tint: Color {
        switch self {
        case .free: .green
        case .reserved: .orange
        case .claimed: .purple
        }
    }

    /// The verb for moving a unit *into* this state, for buttons.
    var actionLabel: String {
        switch self {
        case .free: "Release"
        case .reserved: "Reserve"
        case .claimed: "Mark Claimed"
        }
    }

    static func parse(_ raw: String) -> RewardState {
        let squashed = raw.trimmed.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "")
        if squashed.contains("claim") || squashed == "used" { return .claimed }
        if squashed.contains("reserv") || squashed.contains("hold") { return .reserved }
        return .free
    }
}

// MARK: - Availability

/// The bucket a unit falls into. Derived on read, never stored.
///
/// Ineligibility wins over reward state, so a blacklisted unit can never show
/// up as available however its reward state reads. The declaration order is
/// the order the checks run in, and the order the tabs appear in.
nonisolated enum Availability: String, Codable, CaseIterable, Hashable, DeviceFacet, Sendable,
                               FallbackDecodable {
    case free = "free"
    case reserved = "reserved"
    case claimed = "claimed"
    case blacklisted = "blacklisted"
    case nonUS = "non_us"

    static var decodingFallback: Availability { .free }

    var displayName: String {
        switch self {
        case .free: "Available"
        case .reserved: "Reserved"
        case .claimed: "Claimed"
        case .blacklisted: "Blacklisted"
        case .nonUS: "Non-US"
        }
    }

    var shortName: String {
        switch self {
        case .free: "Free"
        case .reserved: "Reserved"
        case .claimed: "Claimed"
        case .blacklisted: "Blacklisted"
        case .nonUS: "Non-US"
        }
    }

    var symbol: String {
        switch self {
        case .free: "checkmark.circle.fill"
        case .reserved: "bookmark.fill"
        case .claimed: "checkmark.seal.fill"
        case .blacklisted: "exclamationmark.octagon.fill"
        case .nonUS: "globe.badge.chevron.backward"
        }
    }

    var tint: Color {
        switch self {
        case .free: .green
        case .reserved: .orange
        case .claimed: .purple
        case .blacklisted: .red
        case .nonUS: .blue
        }
    }

    /// Whether a unit in this bucket can still be claimed against.
    var isAvailable: Bool { self == .free }

    /// Out of the running entirely — not merely spoken for.
    var isIneligible: Bool { self == .blacklisted || self == .nonUS }

    var detail: String {
        switch self {
        case .free: "Available to claim against."
        case .reserved: "Set aside for a claim that hasn't been submitted."
        case .claimed: "Its reward has already been claimed."
        case .blacklisted: "Reported blacklisted — cannot be used."
        case .nonUS: "Not a US-market unit — not eligible."
        }
    }
}

// MARK: - Pipeline status

nonisolated enum DeviceStatus: String, Codable, CaseIterable, Hashable, DeviceFacet, Sendable,
                               FallbackDecodable {
    case notInstalled   = "not_installed"
    case inProgress     = "in_progress"
    case installed      = "installed"
    case claimedTMobile = "claimed_tmobile"
    case claimedATT     = "claimed_att"
    case claimedVerizon = "claimed_verizon"
    case blacklisted    = "blacklisted"

    static var decodingFallback: DeviceStatus { .notInstalled }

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

    /// A unit out in the field on a live line, and so one that ought to have a
    /// SIM recorded against it.
    var isInService: Bool { self == .installed || isClaimed }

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

// MARK: - Free-text vocabularies

/// Country and carrier stay free-text columns on the wire — the sheets carry a
/// long tail of both — but the form offers the values that account for nearly
/// everything. Typing is what splits one country or carrier across three rows
/// of every count that reads the column.
nonisolated enum Catalog {
    /// USA leads: it is both the common case and the only origin that keeps a
    /// unit reward-eligible.
    static let defaultCountry = "USA"

    static let countries = [defaultCountry, "Australia", "U.K."]

    /// The carriers a Samsung unit can arrive on.
    static let carriers = ["AT&T", "Verizon", "T-Mobile", "Factory Unlocked"]

    static func isListedCountry(_ country: String) -> Bool {
        countries.contains(country.trimmed)
    }

    static func isListedCarrier(_ carrier: String) -> Bool {
        carriers.contains(carrier.trimmed)
    }

    /// Whether the carrier list applies and a choice is required. Samsung stock
    /// is bought carrier-by-carrier and the carrier decides whether a unit can
    /// be activated; the rest of the fleet records it loosely if at all.
    static func requiresCarrier(_ make: DeviceMake) -> Bool { make == .samsung }

    /// Stand-ins used when a unit is marked used before its real line is known.
    ///
    /// A recorded placeholder is honest — it reads as pending — where a blank
    /// field is indistinguishable from stock nobody has touched. Held as
    /// constants so `InventoryIndex` can exempt the number from duplicate
    /// detection: every unit waiting on its real line shares it on purpose.
    static let placeholderPhone = "0000000000"
    static let placeholderHolder = "N/A"
}

// MARK: - Helpers

nonisolated extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
