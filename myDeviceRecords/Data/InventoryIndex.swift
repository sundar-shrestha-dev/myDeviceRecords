//
//  InventoryIndex.swift
//  myDeviceRecords
//
//  Every derived fact about the inventory, computed once per data change.
//
//  The naive version of this recomputes duplicate-IMEI detection inside the
//  per-device issue check, which makes a single "what's wrong with this list"
//  pass quadratic and re-runs it on every SwiftUI body evaluation. Here the
//  whole thing is built in one O(n) pass and cached; views read it for free.
//

import Foundation

struct InventoryIndex: Sendable {

    // MARK: Stored

    let devices: [Device]

    /// Lowercased searchable text per record, built once instead of on every
    /// keystroke of every filter pass.
    private let haystacks: [UUID: String]

    /// IMEIs appearing on more than one record.
    let duplicateIMEIs: Set<String>

    /// Flags per record, worst-first.
    let issues: [UUID: [DeviceIssue]]

    let flaggedIDs: Set<UUID>
    let healthScore: Int

    // Headline counts, tallied in the same pass.
    let total: Int
    let activeCount: Int
    let availableCount: Int
    let claimedCount: Int
    let installedCount: Int
    let blacklistedCount: Int
    let lockedCount: Int
    let usedCount: Int
    let notInstalledCount: Int

    /// Distinct countries present, sorted — powers the country facet without a
    /// second scan.
    let countries: [String]

    // Facet tallies for the dashboard charts.
    let byStatus: [DeviceStatus: Int]
    let byModel: [DeviceModel: Int]
    let byStorage: [StorageTier: Int]
    let byColor: [DeviceColor: Int]
    let byCountry: [String: Int]
    let byActivation: [Activation: Int]
    let issueCounts: [DeviceIssue: Int]

    // MARK: Build

    init(devices: [Device]) {
        self.devices = devices
        self.total = devices.count

        // Pass 1 — IMEI frequency, needed before any record can be judged.
        var imeiFrequency: [String: Int] = [:]
        imeiFrequency.reserveCapacity(devices.count)
        for device in devices { imeiFrequency[device.imei, default: 0] += 1 }
        let duplicates = Set(imeiFrequency.lazy.filter { $0.value > 1 }.map(\.key))
        self.duplicateIMEIs = duplicates

        // Pass 2 — everything else, in one sweep.
        var haystacks: [UUID: String] = [:]
        var issues: [UUID: [DeviceIssue]] = [:]
        var flagged: Set<UUID> = []
        var penalty = 0.0

        var active = 0, available = 0, claimed = 0, installed = 0
        var blacklisted = 0, locked = 0, used = 0, notInstalled = 0

        var statusTally: [DeviceStatus: Int] = [:]
        var modelTally: [DeviceModel: Int] = [:]
        var storageTally: [StorageTier: Int] = [:]
        var colorTally: [DeviceColor: Int] = [:]
        var countryTally: [String: Int] = [:]
        var activationTally: [Activation: Int] = [:]
        var issueTally: [DeviceIssue: Int] = [:]

        haystacks.reserveCapacity(devices.count)
        issues.reserveCapacity(devices.count)

        for device in devices {
            haystacks[device.id] = Self.haystack(for: device)

            let found = Self.issues(for: device, duplicates: duplicates)
            if !found.isEmpty {
                issues[device.id] = found
                flagged.insert(device.id)
                for issue in found {
                    issueTally[issue, default: 0] += 1
                    penalty += issue.weight
                }
            }

            if device.activation == .active { active += 1 }
            if device.status.isClaimed { claimed += 1 }
            if device.status == .installed { installed += 1 }
            if device.status == .notInstalled {
                notInstalled += 1
                if device.blacklist == .clean { available += 1 }
            }
            if device.blacklist == .blacklisted { blacklisted += 1 }
            if device.lock == .locked { locked += 1 }
            if device.isUsed { used += 1 }

            statusTally[device.status, default: 0] += 1
            modelTally[device.model, default: 0] += 1
            storageTally[device.storage, default: 0] += 1
            colorTally[device.color, default: 0] += 1
            countryTally[device.displayCountry, default: 0] += 1
            activationTally[device.activation, default: 0] += 1
        }

        self.haystacks = haystacks
        self.issues = issues
        self.flaggedIDs = flagged

        self.activeCount = active
        self.availableCount = available
        self.claimedCount = claimed
        self.installedCount = installed
        self.blacklistedCount = blacklisted
        self.lockedCount = locked
        self.usedCount = used
        self.notInstalledCount = notInstalled

        self.byStatus = statusTally
        self.byModel = modelTally
        self.byStorage = storageTally
        self.byColor = colorTally
        self.byCountry = countryTally
        self.byActivation = activationTally
        self.issueCounts = issueTally
        self.countries = countryTally.keys.sorted()

        // Penalty is divided by the record count so the score measures the
        // *rate* of problems rather than the raw volume — 3 bad records out of
        // 5 should score far worse than 3 out of 500.
        self.healthScore = devices.isEmpty
            ? 100
            : max(0, min(100, Int((1 - penalty / Double(devices.count)) * 100)))
    }

    static let empty = InventoryIndex(devices: [])

    // MARK: Lookups

    func issues(for device: Device) -> [DeviceIssue] { issues[device.id] ?? [] }
    func isFlagged(_ device: Device) -> Bool { flaggedIDs.contains(device.id) }
    func haystack(for device: Device) -> String { haystacks[device.id] ?? "" }

    var flaggedCount: Int { flaggedIDs.count }

    /// Share of stock that has moved past intake.
    var deploymentRate: Double {
        guard total > 0 else { return 0 }
        return Double(total - notInstalledCount) / Double(total)
    }

    func devices(matching issue: DeviceIssue) -> [Device] {
        devices.filter { issues[$0.id]?.contains(issue) ?? false }
    }

    /// Flagged records, worst-first — the Health drill-down.
    var flaggedDevices: [Device] {
        devices
            .compactMap { device -> (Device, Int)? in
                guard let found = issues[device.id], !found.isEmpty else { return nil }
                return (device, found.map(\.severity).max() ?? 0)
            }
            .sorted { $0.1 == $1.1 ? $0.0.imei < $1.0.imei : $0.1 > $1.1 }
            .map(\.0)
    }

    /// Present issue types, worst-first then by volume.
    var issueSummary: [(issue: DeviceIssue, count: Int)] {
        issueCounts
            .map { (issue: $0.key, count: $0.value) }
            .sorted { ($0.issue.severity, $0.count) > ($1.issue.severity, $1.count) }
    }

    // MARK: Derivation

    private static func haystack(for device: Device) -> String {
        // Includes both the raw and formatted IMEI so "35 168774" matches what
        // the user actually sees on screen, not just the stored digits.
        [
            device.imei,
            device.formattedIMEI,
            device.model.displayName,
            device.model.shortName,
            device.status.displayName,
            device.storage.displayName,
            device.color.displayName,
            device.displayCountry,
            device.carrier,
            device.remark,
            device.lock.displayName,
            device.activation.displayName,
            device.isUsed ? "used" : "new",
        ]
        .joined(separator: " ")
        .lowercased()
    }

    private static func issues(for device: Device, duplicates: Set<String>) -> [DeviceIssue] {
        var found: [DeviceIssue] = []

        if duplicates.contains(device.imei) { found.append(.duplicateIMEI) }
        if !IMEI.isValid(device.imei) { found.append(.invalidIMEI) }
        if device.blacklist == .blacklisted { found.append(.blacklisted) }
        if device.blacklist == .unknown { found.append(.unverified) }

        let remark = device.remark.lowercased()
        if remark.contains("do not use") || remark.contains("donotuse") || remark.contains("do-not-use") {
            found.append(.doNotUse)
        }

        let country = device.country.trimmed.lowercased()
        if country.isEmpty || country == "unknown" { found.append(.missingCountry) }

        return found.sorted { $0.severity > $1.severity }
    }
}
