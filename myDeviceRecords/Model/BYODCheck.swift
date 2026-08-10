//
//  BYODCheck.swift
//  myDeviceRecords
//
//  T-Mobile's BYOD verdict for an IMEI, and what it would change on a record.
//
//  The decoding is hand-written because the payload is someone else's and does
//  not follow one convention: booleans arrive as `true`, as `"Y"`, and as
//  `"SUPPORTED"` by turns, and two of the fields are wrapped in an object named
//  after themselves — `{"lockStatus": {"lockStatus": "LOCKED"}}`. A synthesized
//  decoder would either reject the whole thing or need the shape to hold still,
//  and neither is safe against a vocabulary we don't control.
//

import Foundation

nonisolated struct BYODCheck: Hashable, Sendable {
    var imei: String = ""
    var compatibility: String = ""
    var manufacturer: String = ""
    var marketingName: String = ""
    var blockStatus: String = ""
    var lockStatus: String = ""
    var simType: String = ""
    var esimSupported: Bool?
    var deviceType: String = ""
    var deviceColor: String = ""
    var deviceMemory: String = ""
    var satelliteCompatible: Bool?
    var serviceUp: Bool?
    var validEid: Bool?

    // MARK: Verdict

    /// Whether the network will take this unit. Nil when T-Mobile didn't say.
    var isCompatible: Bool? {
        let verdict = compatibility.lowercased()
        if verdict.isEmpty { return nil }
        if verdict.contains("not compatible") || verdict.contains("incompatible") { return false }
        return verdict.contains("compatible") ? true : nil
    }

    var isBlocked: Bool? {
        let status = blockStatus.uppercased()
        if status.isEmpty { return nil }
        if status == "UNBLOCKED" { return false }
        return status.contains("BLOCK") ? true : nil
    }

    /// The SIM-lock state this implies, or nil when unreported.
    var lock: LockState? {
        switch lockStatus.uppercased() {
        case "LOCKED": .locked
        case "UNLOCKED": .unlocked
        default: nil
        }
    }

    /// A block is T-Mobile reporting the IMEI lost, stolen or unpaid — the same
    /// thing `blacklisted` means here. An explicit UNBLOCKED is worth recording
    /// too: it is a checked verdict, which is what `unknown` says we lack.
    var blacklist: BlacklistState? {
        switch isBlocked {
        case true: .blacklisted
        case false: .clean
        default: nil
        }
    }

    var make: DeviceMake? {
        manufacturer.trimmed.isEmpty ? nil : DeviceMake.parse(manufacturer)
    }

    /// `Galaxy S25 Ultra` → `.galaxyS25Ultra`, matched on the display name so a
    /// model this build has never heard of stays nil rather than guessing.
    var model: DeviceModel? {
        let target = Self.squash(marketingName)
        guard !target.isEmpty else { return nil }
        return DeviceModel.allCases.first {
            $0 != .other && Self.squash($0.displayName) == target
        }
    }

    /// Their figure is gigabytes as a bare string: `"256"`.
    var storage: StorageTier? {
        guard let gigabytes = Int(deviceMemory.trimmed), gigabytes > 0 else { return nil }
        return StorageTier.allCases.first { $0 != .unknown && $0.gigabytes == gigabytes }
    }

    private static func squash(_ value: String) -> String {
        value.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}

// MARK: - Decoding

nonisolated extension BYODCheck {
    /// Reads T-Mobile's payload. Nothing is required — a missing field is a
    /// field they didn't send, not a broken response.
    init(payload: [String: Any]) {
        imei = Self.string(payload["imei"])

        let network = payload["networkCompatibility"] as? [String: Any] ?? [:]
        compatibility = Self.string(network["compatibility"])
        manufacturer = Self.string(network["deviceManufacturer"])
        marketingName = Self.string(network["deviceMarketingName"])

        blockStatus = Self.nested(payload, "blockStatus")
        lockStatus = Self.nested(payload, "lockStatus")

        simType = Self.string(payload["simType"])
        esimSupported = Self.flag(payload["esimSupported"])
        deviceType = Self.string(payload["deviceType"])
        deviceColor = Self.string(payload["deviceColor"])
        deviceMemory = Self.string(payload["deviceMemory"])
        satelliteCompatible = Self.flag(payload["satelliteCompatible"])
        serviceUp = Self.flag(payload["serviceUp"])
        validEid = Self.flag(payload["validEid"])
    }

    private static func string(_ value: Any?) -> String {
        switch value {
        case let text as String: text
        case let number as NSNumber: number.stringValue
        default: ""
        }
    }

    /// Unwraps `{"lockStatus": {"lockStatus": "LOCKED"}}`, tolerating the day
    /// they flatten it.
    private static func nested(_ payload: [String: Any], _ key: String) -> String {
        if let inner = payload[key] as? [String: Any] { return string(inner[key]) }
        return string(payload[key])
    }

    private static func flag(_ value: Any?) -> Bool? {
        if let boolean = value as? Bool { return boolean }
        guard let text = value as? String else { return nil }
        switch text.trimmed.uppercased() {
        case "Y", "YES", "TRUE", "SUPPORTED": return true
        case "N", "NO", "FALSE", "NOT_SUPPORTED", "UNSUPPORTED": return false
        default: return nil
        }
    }
}

// MARK: - Facts

/// One line of the verdict, ready to render.
nonisolated struct BYODFact: Identifiable, Hashable, Sendable {
    enum Tone: Sendable { case good, bad, neutral }

    let label: String
    let value: String
    let tone: Tone

    var id: String { label }
}

nonisolated extension BYODCheck {
    /// The verdict as rows, in the order that matters when holding the handset.
    var facts: [BYODFact] {
        var rows: [BYODFact] = []

        if !compatibility.isEmpty {
            rows.append(.init(
                label: "Network",
                value: compatibility,
                tone: isCompatible == false ? .bad : isCompatible == true ? .good : .neutral
            ))
        }
        if !blockStatus.isEmpty {
            rows.append(.init(
                label: "Block status",
                value: blockStatus,
                tone: isBlocked == true ? .bad : .good
            ))
        }
        if !lockStatus.isEmpty {
            rows.append(.init(
                label: "Carrier lock",
                value: lockStatus,
                tone: lock == .locked ? .bad : .good
            ))
        }

        let identified = [manufacturer, marketingName].filter { !$0.isEmpty }.joined(separator: " ")
        if !identified.isEmpty {
            rows.append(.init(label: "Identified as", value: identified, tone: .neutral))
        }
        if !deviceMemory.isEmpty {
            rows.append(.init(label: "Capacity", value: "\(deviceMemory) GB", tone: .neutral))
        }
        if !deviceColor.isEmpty {
            rows.append(.init(label: "Finish", value: deviceColor, tone: .neutral))
        }
        if let esimSupported {
            rows.append(.init(
                label: "eSIM",
                value: esimSupported ? "Supported" : "Not supported",
                tone: esimSupported ? .good : .neutral
            ))
        }
        if !simType.isEmpty {
            rows.append(.init(label: "SIM type", value: simType, tone: .neutral))
        }
        if let satelliteCompatible {
            rows.append(.init(
                label: "Satellite",
                value: satelliteCompatible ? "Compatible" : "Not compatible",
                tone: .neutral
            ))
        }

        return rows
    }
}

// MARK: - Proposals

/// A single edit this verdict would make to a record.
nonisolated struct BYODProposal: Identifiable, Hashable, Sendable {
    let label: String
    let from: String
    let to: String
    /// Applied to a draft record. Held as a case rather than a closure so the
    /// type stays Hashable and can drive a SwiftUI list.
    let change: Change

    enum Change: Hashable, Sendable {
        case lock(LockState)
        case blacklist(BlacklistState)
        case make(DeviceMake)
        case model(DeviceModel)
        case storage(StorageTier)
    }

    var id: String { label }
}

nonisolated extension BYODCheck {
    /// What this verdict would change, or nothing when the record agrees.
    ///
    /// Identity fields — make, model, capacity — are only proposed where the
    /// record is blank or non-committal. T-Mobile's device database is good but
    /// it is not the authority on what is physically in the box, and replacing
    /// a hand-entered model with theirs is not an improvement. The two fields
    /// they *are* authoritative on, lock and block, are proposed whenever they
    /// disagree.
    ///
    /// Finish is deliberately never proposed: their vocabulary is their own
    /// ("Titanium Silverblue") and ours is Apple's, so mapping between them
    /// would be a guess, and a guessed finish counts as a recorded one.
    func proposals(for device: Device) -> [BYODProposal] {
        var found: [BYODProposal] = []

        if let lock, lock != device.lock {
            found.append(.init(
                label: "SIM lock",
                from: device.lock.displayName,
                to: lock.displayName,
                change: .lock(lock)
            ))
        }

        if let blacklist, blacklist != device.blacklist {
            found.append(.init(
                label: "Blacklist",
                from: device.blacklist.displayName,
                to: blacklist.displayName,
                change: .blacklist(blacklist)
            ))
        }

        if let make, device.make == .other, make != device.make {
            found.append(.init(
                label: "Make",
                from: device.make.displayName,
                to: make.displayName,
                change: .make(make)
            ))
        }

        if let model, device.model == .other, model != device.model {
            found.append(.init(
                label: "Model",
                from: device.model.displayName,
                to: model.displayName,
                change: .model(model)
            ))
        }

        if let storage, device.storage == .unknown, storage != device.storage {
            found.append(.init(
                label: "Capacity",
                from: device.storage.displayName,
                to: storage.displayName,
                change: .storage(storage)
            ))
        }

        return found
    }
}

nonisolated extension Device {
    /// Returns a copy with the given proposals applied.
    func applying(_ proposals: [BYODProposal]) -> Device {
        var updated = self
        for proposal in proposals {
            switch proposal.change {
            case .lock(let value): updated.lock = value
            case .blacklist(let value): updated.blacklist = value
            case .make(let value): updated.make = value
            case .model(let value): updated.model = value
            case .storage(let value): updated.storage = value
            }
        }
        return updated
    }
}
