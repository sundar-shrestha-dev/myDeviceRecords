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

    /// Lines assigned to more than one unit. Blank numbers are excluded —
    /// "no line" is not a collision, and most of the Apple sheet has none.
    let duplicatePhoneNumbers: Set<String>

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

    // Fleet composition. Non-Apple units carry a line and a holder, which the
    // Apple sheet never recorded, so those get their own headline numbers.
    let appleCount: Int
    let nonAppleCount: Int
    let assignedCount: Int
    let withLineCount: Int
    let withSIMCount: Int

    /// Distinct countries present, sorted — powers the country facet without a
    /// second scan.
    let countries: [String]

    /// Distinct holders present, sorted. Free text on the server, so this is
    /// the only source of truth for the facet.
    let assignees: [String]

    // Facet tallies for the dashboard charts.
    let byStatus: [DeviceStatus: Int]
    let byMake: [DeviceMake: Int]
    let byModel: [DeviceModel: Int]
    let byStorage: [StorageTier: Int]
    let byColor: [DeviceColor: Int]
    let byCountry: [String: Int]
    let byActivation: [Activation: Int]
    let byAvailability: [Availability: Int]
    let byRewardState: [RewardState: Int]
    let byAssignee: [String: Int]
    let issueCounts: [DeviceIssue: Int]

    /// Units on the tracking board, newest onto it first, and how many of
    /// those are settled for the cycle they are in.
    let trackedDevices: [Device]
    let trackedPaidCount: Int

    /// Reward claims grouped by the person they belong to, attention first.
    let claimGroups: [ClaimGroup]

    // MARK: Build

    init(devices: [Device]) {
        self.devices = devices
        self.total = devices.count

        // Pass 1 — cross-row frequencies, needed before any record can be
        // judged. A duplicate is a property of the set, not of a record.
        var imeiFrequency: [String: Int] = [:]
        var numberFrequency: [String: Int] = [:]
        imeiFrequency.reserveCapacity(devices.count)
        for device in devices {
            imeiFrequency[device.imei, default: 0] += 1
            let number = device.phoneNumber.trimmed
            // The placeholder is shared on purpose by every unit put into
            // service before its real line is known, so counting it would flag
            // the whole backlog and bury the genuine collisions.
            if !number.isEmpty, number != Catalog.placeholderPhone {
                numberFrequency[number, default: 0] += 1
            }
        }
        let duplicates = Set(imeiFrequency.lazy.filter { $0.value > 1 }.map(\.key))
        let duplicateNumbers = Set(numberFrequency.lazy.filter { $0.value > 1 }.map(\.key))
        self.duplicateIMEIs = duplicates
        self.duplicatePhoneNumbers = duplicateNumbers

        // Pass 2 — everything else, in one sweep.
        var haystacks: [UUID: String] = [:]
        var issues: [UUID: [DeviceIssue]] = [:]
        var flagged: Set<UUID> = []
        var penalty = 0.0

        var active = 0, available = 0, claimed = 0, installed = 0
        var blacklisted = 0, locked = 0, used = 0, notInstalled = 0
        var apple = 0, assigned = 0, withLine = 0, withSIM = 0
        var tracked: [Device] = [], trackedPaid = 0

        var statusTally: [DeviceStatus: Int] = [:]
        var makeTally: [DeviceMake: Int] = [:]
        var modelTally: [DeviceModel: Int] = [:]
        var storageTally: [StorageTier: Int] = [:]
        var colorTally: [DeviceColor: Int] = [:]
        var countryTally: [String: Int] = [:]
        var activationTally: [Activation: Int] = [:]
        var availabilityTally: [Availability: Int] = [:]
        var rewardTally: [RewardState: Int] = [:]
        var assigneeTally: [String: Int] = [:]
        var issueTally: [DeviceIssue: Int] = [:]

        haystacks.reserveCapacity(devices.count)
        issues.reserveCapacity(devices.count)

        for device in devices {
            haystacks[device.id] = Self.haystack(for: device)

            let found = Self.issues(
                for: device,
                duplicateIMEIs: duplicates,
                duplicateNumbers: duplicateNumbers
            )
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

            if device.make == .apple { apple += 1 }
            if device.isAssigned {
                assigned += 1
                assigneeTally[device.assignedTo.trimmed, default: 0] += 1
            }
            if device.hasLine { withLine += 1 }
            if device.hasSIM { withSIM += 1 }
            if device.isTracked {
                tracked.append(device)
                if device.isPaid { trackedPaid += 1 }
            }

            statusTally[device.status, default: 0] += 1
            makeTally[device.make, default: 0] += 1
            modelTally[device.model, default: 0] += 1
            storageTally[device.storage, default: 0] += 1
            colorTally[device.color, default: 0] += 1
            countryTally[device.displayCountry, default: 0] += 1
            activationTally[device.activation, default: 0] += 1
            availabilityTally[device.availability, default: 0] += 1
            rewardTally[device.rewardState, default: 0] += 1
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

        self.appleCount = apple
        self.nonAppleCount = devices.count - apple
        self.assignedCount = assigned
        self.withLineCount = withLine
        self.withSIMCount = withSIM

        self.byStatus = statusTally
        self.byMake = makeTally
        self.byModel = modelTally
        self.byStorage = storageTally
        self.byColor = colorTally
        self.byCountry = countryTally
        self.byActivation = activationTally
        self.byAvailability = availabilityTally
        self.byRewardState = rewardTally
        self.byAssignee = assigneeTally
        self.issueCounts = issueTally
        self.countries = countryTally.keys.sorted()
        self.assignees = assigneeTally.keys.sorted { $0.lowercased() < $1.lowercased() }

        // Sorted here rather than at every call site: the board, the tab
        // badge and the dashboard tile all want the same order.
        self.trackedDevices = tracked.sorted {
            ($0.trackedAt ?? .distantPast) > ($1.trackedAt ?? .distantPast)
        }
        self.trackedPaidCount = trackedPaid

        self.claimGroups = ClaimGroup.build(from: devices)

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

    func count(of bucket: Availability) -> Int { byAvailability[bucket] ?? 0 }

    var flaggedCount: Int { flaggedIDs.count }

    /// Units on the tracking board.
    var trackedCount: Int { trackedDevices.count }

    /// Tracked units still to settle — the number the board is usually opened
    /// to answer.
    var trackedUnpaidCount: Int { trackedCount - trackedPaidCount }

    /// Distinct lines being watched. Numbers rather than handsets: two units
    /// sharing a line is one line.
    var trackedLineCount: Int {
        Set(trackedDevices.filter(\.hasLine).map(\.phoneNumber.trimmed)).count
    }

    /// The board, grouped by holder.
    func trackingGroups(order: TrackingGroup.Order = .recent) -> [TrackingGroup] {
        TrackingGroup.build(from: trackedDevices, order: order)
    }

    /// Units still free to be claimed against — the headline reward number.
    var freeCount: Int { count(of: .free) }
    var reservedCount: Int { count(of: .reserved) }
    var rewardClaimedCount: Int { count(of: .claimed) }
    /// Out of the running entirely: blacklisted or not a US-market unit.
    var ineligibleCount: Int { count(of: .blacklisted) + count(of: .nonUS) }

    /// Share of stock that has moved past intake.
    var deploymentRate: Double {
        guard total > 0 else { return 0 }
        return Double(total - notInstalledCount) / Double(total)
    }

    func devices(matching issue: DeviceIssue) -> [Device] {
        devices.filter { issues[$0.id]?.contains(issue) ?? false }
    }

    /// Billing cycles falling due within `days`, plus ones missed in the last
    /// `overdueDays`. Soonest first; overdue entries carry a negative count.
    ///
    /// A one-off scan rather than a stored tally: it depends on today's date,
    /// which an index built yesterday and read this morning would get wrong.
    func billingDue(
        within days: Int = 14,
        overdueDays: Int = 30,
        now: Date = Date()
    ) -> [BillingDue] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        return devices
            .compactMap { device -> BillingDue? in
                guard let due = device.billingCycleAt else { return nil }
                let daysUntil = calendar.dateComponents(
                    [.day], from: today, to: calendar.startOfDay(for: due)
                ).day ?? 0
                guard daysUntil >= -overdueDays, daysUntil <= days else { return nil }
                return BillingDue(device: device, dueAt: due, daysUntil: daysUntil)
            }
            .sorted { $0.daysUntil == $1.daysUntil ? $0.device.imei < $1.device.imei : $0.daysUntil < $1.daysUntil }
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

    /// Colliding rows grouped by the IMEI they share, so they can be compared.
    var duplicateIMEIGroups: [(value: String, devices: [Device])] {
        group(by: \.imei, within: duplicateIMEIs)
    }

    /// Lines billed against more than one handset — either a stale record or a
    /// genuine double-provision, and both need a human.
    var duplicateNumberGroups: [(value: String, devices: [Device])] {
        group(by: \.phoneNumber, within: duplicatePhoneNumbers)
            .map { (Phone.formatDisplay($0.value), $0.devices) }
    }

    private func group(
        by field: KeyPath<Device, String>,
        within values: Set<String>
    ) -> [(value: String, devices: [Device])] {
        var buckets: [String: [Device]] = [:]
        for device in devices where values.contains(device[keyPath: field]) {
            buckets[device[keyPath: field], default: []].append(device)
        }
        return buckets
            .map { (value: $0.key, devices: $0.value) }
            .sorted { ($0.devices.count, $1.value) > ($1.devices.count, $0.value) }
    }

    /// Claim groups that need a human, in the order they should be worked.
    var claimGroupsNeedingAttention: [ClaimGroup] {
        claimGroups.filter(\.needsAttention)
    }

    // MARK: Derivation

    private static func haystack(for device: Device) -> String {
        // Includes both the raw and formatted forms of the IMEI and the phone
        // number so "35 168774" and "214-656" match what the user actually
        // sees on screen, not just the stored digits.
        [
            device.imei,
            device.formattedIMEI,
            device.imei2,
            device.serialNumber,
            device.phoneNumber,
            device.formattedPhoneNumber,
            device.iccid,
            device.formattedICCID,
            device.assignedTo,
            device.claimedBy,
            device.claimReference,
            device.make.displayName,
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
            device.availability.displayName,
            device.rewardState.displayName,
            device.isUsed ? "used" : "new",
            device.isNonUS ? "non-us" : "",
        ]
        .joined(separator: " ")
        .lowercased()
    }

    /// Mirrors app/services/issues.py, including the order of the checks.
    private static func issues(
        for device: Device,
        duplicateIMEIs: Set<String>,
        duplicateNumbers: Set<String>
    ) -> [DeviceIssue] {
        var found: [DeviceIssue] = []

        if duplicateIMEIs.contains(device.imei) { found.append(.duplicateIMEI) }
        if !IMEI.isValid(device.imei) { found.append(.invalidIMEI) }
        if device.blacklist == .blacklisted { found.append(.blacklisted) }
        if device.blacklist == .previouslyClaimed { found.append(.previouslyClaimed) }
        if device.blacklist == .unknown { found.append(.unverified) }

        let number = device.phoneNumber.trimmed
        if !number.isEmpty, duplicateNumbers.contains(number) {
            found.append(.duplicatePhoneNumber)
        }

        // A unit in the field on a live line but with no SIM on file can't be
        // reconciled against a carrier bill.
        if device.status.isInService, !number.isEmpty, !device.hasSIM {
            found.append(.missingSIM)
        }

        let remark = device.remark.lowercased().replacingOccurrences(of: " !", with: "")
        if remark.contains("do not use") || remark.contains("donotuse") || remark.contains("do-not-use") {
            found.append(.doNotUse)
        }

        let country = device.country.trimmed.lowercased()
        if country.isEmpty || country == "unknown" { found.append(.missingCountry) }

        return found.sorted { $0.severity > $1.severity }
    }
}

// MARK: - Billing

/// One unit whose billing cycle is near.
nonisolated struct BillingDue: Identifiable, Hashable, Sendable {
    let device: Device
    let dueAt: Date
    /// Negative once the date has passed.
    let daysUntil: Int

    var id: UUID { device.id }
    var isOverdue: Bool { daysUntil < 0 }

    var relativeText: String {
        switch daysUntil {
        case ..<(-1): "\(-daysUntil) days overdue"
        case -1: "Yesterday"
        case 0: "Today"
        case 1: "Tomorrow"
        default: "In \(daysUntil) days"
        }
    }
}
