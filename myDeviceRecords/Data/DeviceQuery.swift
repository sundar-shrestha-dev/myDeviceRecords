//
//  DeviceQuery.swift
//  myDeviceRecords
//
//  One value describing everything the user has asked of the list: what to
//  search for, what to keep, how to order it, and how to group it. Keeping it
//  as a single Codable value means a query can be saved, restored, and diffed.
//

import SwiftUI

// MARK: - Sorting

nonisolated enum SortField: String, CaseIterable, Identifiable, Codable, Sendable {
    case dateAdded, make, model, status, capacity, imei, country, carrier, condition
    case availability, assignee, line, billingCycle

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .dateAdded: "Date Added"
        case .make: "Manufacturer"
        case .model: "Model"
        case .status: "Status"
        case .capacity: "Capacity"
        case .imei: "IMEI"
        case .country: "Country"
        case .carrier: "Carrier"
        case .condition: "Condition"
        case .availability: "Availability"
        case .assignee: "Assigned To"
        case .line: "Phone Number"
        case .billingCycle: "Billing Cycle"
        }
    }

    var symbol: String {
        switch self {
        case .dateAdded: "calendar"
        case .make: "building.2.fill"
        case .model: "iphone.gen3"
        case .status: "flag.fill"
        case .capacity: "internaldrive.fill"
        case .imei: "number"
        case .country: "globe"
        case .carrier: "antenna.radiowaves.left.and.right"
        case .condition: "sparkles"
        case .availability: "checkmark.circle.fill"
        case .assignee: "person.fill"
        case .line: "phone.fill"
        case .billingCycle: "calendar.badge.clock"
        }
    }

    /// Labels the direction toggle in the language of the field, so the user
    /// isn't left guessing what "ascending" means for a date or a capacity.
    func directionLabel(ascending: Bool) -> String {
        switch self {
        case .dateAdded: ascending ? "Oldest first" : "Newest first"
        case .capacity: ascending ? "Smallest first" : "Largest first"
        case .status: ascending ? "Earliest stage" : "Latest stage"
        case .condition: ascending ? "New first" : "Used first"
        case .availability: ascending ? "Available first" : "Ineligible first"
        case .billingCycle: ascending ? "Due soonest" : "Due latest"
        default: ascending ? "A → Z" : "Z → A"
        }
    }
}

// MARK: - Grouping

nonisolated enum GroupBy: String, CaseIterable, Identifiable, Codable, Sendable {
    case none, make, model, status, storage, color, country, activation, lock, condition, health
    case availability, assignee, claim

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: "No Grouping"
        case .make: "Manufacturer"
        case .model: "Model"
        case .status: "Status"
        case .storage: "Capacity"
        case .color: "Finish"
        case .country: "Country"
        case .activation: "Activation"
        case .lock: "SIM Lock"
        case .condition: "Condition"
        case .health: "Health"
        case .availability: "Availability"
        case .assignee: "Assigned To"
        case .claim: "Claim"
        }
    }

    var symbol: String {
        switch self {
        case .none: "list.bullet"
        case .make: "building.2.fill"
        case .model: "iphone.gen3"
        case .status: "flag.fill"
        case .storage: "internaldrive.fill"
        case .color: "paintpalette.fill"
        case .country: "globe"
        case .activation: "checkmark.seal.fill"
        case .lock: "lock.fill"
        case .condition: "sparkles"
        case .health: "heart.text.square.fill"
        case .availability: "checkmark.circle.fill"
        case .assignee: "person.fill"
        case .claim: "person.badge.shield.checkmark.fill"
        }
    }
}

// MARK: - Condition

nonisolated enum ConditionFilter: String, CaseIterable, Identifiable, Codable, Sendable {
    case any, new, used

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .any: "Any"
        case .new: "New"
        case .used: "Used"
        }
    }
}

// MARK: - Line and market

/// Whether a unit carries a phone number, and whether its SIM is on file.
/// Blank throughout the Apple sheet, so "any" has to stay the default or the
/// list would appear to lose half the inventory.
nonisolated enum PresenceFilter: String, CaseIterable, Identifiable, Codable, Sendable {
    case any, present, absent

    var id: String { rawValue }

    func label(present: String, absent: String) -> String {
        switch self {
        case .any: "Any"
        case .present: present
        case .absent: absent
        }
    }

    /// Whether a record with `hasValue` passes this filter.
    func accepts(_ hasValue: Bool) -> Bool {
        switch self {
        case .any: true
        case .present: hasValue
        case .absent: !hasValue
        }
    }
}

/// Market eligibility. An explicit facet rather than a country search, because
/// a blank country means unrecorded, not foreign.
nonisolated enum MarketFilter: String, CaseIterable, Identifiable, Codable, Sendable {
    case any, us, nonUS

    var id: String { rawValue }
    var displayName: String {
        switch self {
        case .any: "Any"
        case .us: "US Only"
        case .nonUS: "Non-US"
        }
    }
}

// MARK: - Query

nonisolated struct DeviceQuery: Codable, Equatable, Sendable {
    var searchText: String = ""

    var makes: Set<DeviceMake> = []
    var models: Set<DeviceModel> = []
    var statuses: Set<DeviceStatus> = []
    var storages: Set<StorageTier> = []
    var colors: Set<DeviceColor> = []
    var blacklists: Set<BlacklistState> = []
    var locks: Set<LockState> = []
    var activations: Set<Activation> = []
    var countries: Set<String> = []
    var issues: Set<DeviceIssue> = []
    var condition: ConditionFilter = .any
    var onlyFlagged = false

    /// The derived bucket — the reward pipeline's primary facet.
    var availabilities: Set<Availability> = []
    var assignees: Set<String> = []
    var line: PresenceFilter = .any
    var sim: PresenceFilter = .any
    var market: MarketFilter = .any
    var onlyPrimary = false

    var sort: SortField = .dateAdded
    var sortAscending = false
    var groupBy: GroupBy = .none

    // MARK: Facet state

    /// Number of active constraints, excluding the search text — drives the
    /// badge on the filter button.
    var activeFilterCount: Int {
        makes.count + models.count + statuses.count + storages.count + colors.count
            + blacklists.count + locks.count + activations.count
            + countries.count + issues.count
            + availabilities.count + assignees.count
            + (condition == .any ? 0 : 1)
            + (onlyFlagged ? 1 : 0)
            + (line == .any ? 0 : 1)
            + (sim == .any ? 0 : 1)
            + (market == .any ? 0 : 1)
            + (onlyPrimary ? 1 : 0)
    }

    var hasFilters: Bool { activeFilterCount > 0 }
    var hasSearch: Bool { !searchText.trimmed.isEmpty }
    var isEmpty: Bool { !hasFilters && !hasSearch }

    mutating func clearFilters() {
        let keptSort = sort
        let keptAscending = sortAscending
        let keptGroup = groupBy
        let keptSearch = searchText
        self = DeviceQuery()
        sort = keptSort
        sortAscending = keptAscending
        groupBy = keptGroup
        searchText = keptSearch
    }

    mutating func clearAll() {
        self = DeviceQuery(sort: sort, sortAscending: sortAscending, groupBy: groupBy)
    }

    /// Human-readable list of what's currently applied, for the results header.
    @MainActor var summaryChips: [String] {
        var chips: [String] = []
        if !availabilities.isEmpty {
            chips.append(label("Availability", availabilities.map(\.shortName)))
        }
        if !makes.isEmpty { chips.append(label("Make", makes.map(\.displayName))) }
        if !models.isEmpty { chips.append(label("Model", models.map(\.shortName))) }
        if !statuses.isEmpty { chips.append(label("Status", statuses.map(\.shortName))) }
        if !storages.isEmpty { chips.append(label("Capacity", storages.map(\.displayName))) }
        if !colors.isEmpty { chips.append(label("Finish", colors.map(\.displayName))) }
        if !blacklists.isEmpty { chips.append(label("Blacklist", blacklists.map(\.displayName))) }
        if !locks.isEmpty { chips.append(label("Lock", locks.map(\.displayName))) }
        if !activations.isEmpty { chips.append(label("Activation", activations.map(\.displayName))) }
        if !countries.isEmpty { chips.append(label("Country", Array(countries))) }
        if !issues.isEmpty { chips.append(label("Issue", issues.map(\.title))) }
        if !assignees.isEmpty { chips.append(label("Assigned", Array(assignees))) }
        if condition != .any { chips.append("Condition: \(condition.displayName)") }
        if line != .any { chips.append("Line: \(line.label(present: "Has line", absent: "No line"))") }
        if sim != .any { chips.append("SIM: \(sim.label(present: "Has SIM", absent: "No SIM"))") }
        if market != .any { chips.append("Market: \(market.displayName)") }
        if onlyPrimary { chips.append("Primary line only") }
        if onlyFlagged { chips.append("Flagged only") }
        return chips
    }

    private func label(_ name: String, _ values: [String]) -> String {
        values.count == 1 ? "\(name): \(values[0])" : "\(name): \(values.count) selected"
    }
}

// MARK: - Search terms

/// A single search token. Supports `field:value` scoping so a user can write
/// `status:installed 2tb` and mean it, instead of hoping a bare substring
/// happens to land in the right column.
struct SearchTerm: Equatable, Sendable {
    enum Scope: String, CaseIterable, Sendable {
        case any, imei, make, model, status, carrier, country, note, storage, color
        case phone, iccid, sim, serial, assigned, claim

        var hint: String {
            switch self {
            case .any: "anything"
            case .imei: "IMEI"
            case .make: "manufacturer"
            case .model: "model"
            case .status: "status"
            case .carrier: "carrier"
            case .country: "country"
            case .note: "note"
            case .storage: "capacity"
            case .color: "finish"
            case .phone: "phone number"
            case .iccid: "ICCID (SIM)"
            case .sim: "ICCID"
            case .serial: "serial number"
            case .assigned: "assigned holder"
            case .claim: "claim holder or reference"
            }
        }
    }

    let scope: Scope
    let text: String

    static func parse(_ raw: String) -> [SearchTerm] {
        joiningNumbers(in: raw.lowercased())
            .split(whereSeparator: \.isWhitespace)
            .compactMap { token in
                let piece = String(token)
                guard let separator = piece.firstIndex(of: ":") else {
                    return SearchTerm(scope: .any, text: piece)
                }
                let name = String(piece[piece.startIndex..<separator])
                let value = String(piece[piece.index(after: separator)...])
                guard !value.isEmpty, let scope = Scope(rawValue: name) else {
                    // "12:30" or an unknown prefix — treat the whole thing as text.
                    return SearchTerm(scope: .any, text: piece)
                }
                return SearchTerm(scope: scope, text: value)
            }
    }

    /// A phone number or an ICCID typed the way it is printed — `(972)
    /// 520-4786`, `+1 972 520 4786`, `8901 2600 0000 0000 177` — closed up
    /// into one term of bare digits, the way both are stored.
    ///
    /// Left alone, the spaces split it into several terms that each match some
    /// other unit's digits, and the brackets and `+1` match nothing at all.
    /// Only a run that adds up to a line (10 digits, or 11 from a leading 1)
    /// or an ICCID (19–20 from the 89 prefix) is joined, so `s25 256`, a
    /// spaced IMEI and a holder's name followed by a number stay as typed.
    static func joiningNumbers(in text: String) -> String {
        guard let pattern = try? Regex(#"[+(]*\d[\d ().\-]*\d"#) else { return text }
        return text.replacing(pattern) { match in
            let run = String(text[match.range])
            let digits = run.filter(\.isNumber)
            guard digits.count < run.count else { return run }  // nothing to strip
            if (19...20).contains(digits.count), digits.hasPrefix("89") { return digits }
            if digits.count == 10 || (digits.count == 11 && digits.hasPrefix("1")) {
                return Phone.normalize(digits)
            }
            return run
        }
    }

    /// Whether this term matches a record. `haystack` is the precomputed
    /// all-fields blob; scoped terms bypass it and check one field.
    func matches(_ device: Device, haystack: String) -> Bool {
        switch scope {
        case .any:      haystack.contains(text)
                     || Self.punctuatedDigitsMatch(device.phoneNumber, text)
                     || Self.punctuatedDigitsMatch(device.iccid, text)
        case .imei:     device.imei.contains(text)
                     || device.formattedIMEI.lowercased().contains(text)
                     || device.imei2.contains(text)
        case .make:     device.make.displayName.lowercased().contains(text)
        case .model:    device.modelDisplayName.lowercased().contains(text)
                     || device.model.shortName.lowercased().contains(text)
        case .status:   device.status.displayName.lowercased().contains(text)
                     || device.status.shortName.lowercased().contains(text)
        case .carrier:  device.carrier.lowercased().contains(text)
        case .country:  device.displayCountry.lowercased().contains(text)
        case .note:     device.remark.lowercased().contains(text)
        case .storage:  device.storage.displayName.lowercased()
                            .replacingOccurrences(of: " ", with: "")
                            .contains(text.replacingOccurrences(of: " ", with: ""))
        case .color:    device.color.displayName.lowercased().contains(text)
        // Numbers are stored as bare digits, so "214-656" only matches once
        // the separators the user typed are stripped back off.
        case .phone:    Self.digitsMatch(device.phoneNumber, Phone.normalize(text))
                     || device.formattedPhoneNumber.contains(text)
        case .iccid, .sim: Self.digitsMatch(device.iccid, text)
        case .serial:   device.serialNumber.lowercased().contains(text)
        case .assigned: device.assignedTo.lowercased().contains(text)
        case .claim:    device.claimedBy.lowercased().contains(text)
                     || device.claimReference.lowercased().contains(text)
        }
    }

    /// Compares two digit strings ignoring whatever separators either side
    /// happens to carry.
    private static func digitsMatch(_ stored: String, _ typed: String) -> Bool {
        let needle = typed.filter(\.isNumber)
        guard !needle.isEmpty else { return false }
        return stored.filter(\.isNumber).contains(needle)
    }

    /// A bare term of digits and punctuation — part of a number copied as
    /// `972.520`, `(972)` or `8901-2600-0000` — matched on its digits. Terms
    /// with letters stay with the haystack, so `s25-ultra` doesn't become a
    /// search for 25, and fewer than three digits (`+1`) are too common to mean
    /// anything.
    private static func punctuatedDigitsMatch(_ stored: String, _ typed: String) -> Bool {
        guard typed.contains(where: { !$0.isNumber }),
              typed.allSatisfy({ $0.isNumber || "-.()+".contains($0) }),
              typed.filter(\.isNumber).count >= 3
        else { return false }
        return digitsMatch(stored, typed)
    }
}

// MARK: - Results

struct DeviceGroup: Identifiable, Sendable {
    let id: String
    let title: String
    let symbol: String
    let tint: Color
    let devices: [Device]

    var count: Int { devices.count }
}

struct QueryResult: Sendable {
    let groups: [DeviceGroup]
    let total: Int
    let isGrouped: Bool

    /// Flattened, for callers that don't care about sections.
    var allDevices: [Device] { groups.flatMap(\.devices) }
    var isEmpty: Bool { total == 0 }

    static let empty = QueryResult(groups: [], total: 0, isGrouped: false)
}

// MARK: - Engine

enum QueryEngine {

    /// Applies a query to an indexed inventory.
    ///
    /// Single filtering pass with set membership checks (O(1) each) against the
    /// precomputed index, then one sort, then grouping.
    static func run(_ query: DeviceQuery, on index: InventoryIndex) -> QueryResult {
        let terms = SearchTerm.parse(query.searchText.trimmed)

        let matched = index.devices.filter { device in
            if !query.makes.isEmpty, !query.makes.contains(device.make) { return false }
            if !query.availabilities.isEmpty,
               !query.availabilities.contains(device.availability) { return false }
            if !query.assignees.isEmpty,
               !query.assignees.contains(device.assignedTo.trimmed) { return false }
            if !query.models.isEmpty, !query.models.contains(device.model) { return false }
            if !query.statuses.isEmpty, !query.statuses.contains(device.status) { return false }
            if !query.storages.isEmpty, !query.storages.contains(device.storage) { return false }
            if !query.colors.isEmpty, !query.colors.contains(device.color) { return false }
            if !query.blacklists.isEmpty, !query.blacklists.contains(device.blacklist) { return false }
            if !query.locks.isEmpty, !query.locks.contains(device.lock) { return false }
            if !query.activations.isEmpty, !query.activations.contains(device.activation) { return false }
            if !query.countries.isEmpty, !query.countries.contains(device.displayCountry) { return false }

            switch query.condition {
            case .any: break
            case .new: if device.isUsed { return false }
            case .used: if !device.isUsed { return false }
            }

            if !query.line.accepts(device.hasLine) { return false }
            if !query.sim.accepts(device.hasSIM) { return false }

            switch query.market {
            case .any: break
            case .us: if device.isNonUS { return false }
            case .nonUS: if !device.isNonUS { return false }
            }

            if query.onlyPrimary, !device.isPrimary { return false }
            if query.onlyFlagged, !index.isFlagged(device) { return false }

            if !query.issues.isEmpty {
                let found = Set(index.issues(for: device))
                if found.isDisjoint(with: query.issues) { return false }
            }

            if !terms.isEmpty {
                let haystack = index.haystack(for: device)
                // Every term must match — narrowing as you type is the useful
                // behaviour; OR would widen results with each extra word.
                for term in terms where !term.matches(device, haystack: haystack) {
                    return false
                }
            }

            return true
        }

        let sorted = sort(matched, by: query.sort, ascending: query.sortAscending, index: index)
        return group(sorted, by: query.groupBy, index: index)
    }

    // MARK: Sorting

    private static func sort(
        _ devices: [Device],
        by field: SortField,
        ascending: Bool,
        index: InventoryIndex
    ) -> [Device] {
        devices.sorted { lhs, rhs in
            let ordered: Bool
            switch field {
            case .dateAdded:
                ordered = lhs.dateAdded == rhs.dateAdded
                    ? lhs.imei < rhs.imei
                    : lhs.dateAdded < rhs.dateAdded
            case .make:
                ordered = lhs.make.displayName == rhs.make.displayName
                    ? lhs.imei < rhs.imei
                    : lhs.make.displayName < rhs.make.displayName
            case .model:
                ordered = lhs.modelDisplayName == rhs.modelDisplayName
                    ? lhs.imei < rhs.imei
                    : lhs.modelDisplayName < rhs.modelDisplayName
            case .availability:
                // By declaration order, so ascending runs free → ineligible.
                let left = Availability.allCases.firstIndex(of: lhs.availability) ?? 0
                let right = Availability.allCases.firstIndex(of: rhs.availability) ?? 0
                ordered = left == right ? lhs.imei < rhs.imei : left < right
            case .assignee:
                // Unassigned sorts last ascending; an empty string would
                // otherwise float to the top and bury the real holders.
                let left = lhs.assignedTo.trimmed.isEmpty
                    ? "\u{10FFFF}" : lhs.assignedTo.lowercased()
                let right = rhs.assignedTo.trimmed.isEmpty
                    ? "\u{10FFFF}" : rhs.assignedTo.lowercased()
                ordered = left == right ? lhs.imei < rhs.imei : left < right
            case .line:
                let left = lhs.phoneNumber.isEmpty ? "\u{10FFFF}" : lhs.phoneNumber
                let right = rhs.phoneNumber.isEmpty ? "\u{10FFFF}" : rhs.phoneNumber
                ordered = left == right ? lhs.imei < rhs.imei : left < right
            case .billingCycle:
                // No date sorts last either way: "due soonest" should lead
                // with real dates, not with the units that have none.
                let left = lhs.billingCycleAt ?? .distantFuture
                let right = rhs.billingCycleAt ?? .distantFuture
                ordered = left == right ? lhs.imei < rhs.imei : left < right
            case .status:
                ordered = lhs.status.stage == rhs.status.stage
                    ? lhs.imei < rhs.imei
                    : lhs.status.stage < rhs.status.stage
            case .capacity:
                ordered = lhs.storage.gigabytes == rhs.storage.gigabytes
                    ? lhs.imei < rhs.imei
                    : lhs.storage.gigabytes < rhs.storage.gigabytes
            case .imei:
                ordered = lhs.imei < rhs.imei
            case .country:
                ordered = lhs.displayCountry == rhs.displayCountry
                    ? lhs.imei < rhs.imei
                    : lhs.displayCountry < rhs.displayCountry
            case .carrier:
                // Blank carriers sort last in ascending order; an empty string
                // would otherwise float to the top and bury the real values.
                let left = lhs.carrier.isEmpty ? "\u{10FFFF}" : lhs.carrier.lowercased()
                let right = rhs.carrier.isEmpty ? "\u{10FFFF}" : rhs.carrier.lowercased()
                ordered = left == right ? lhs.imei < rhs.imei : left < right
            case .condition:
                ordered = lhs.isUsed == rhs.isUsed
                    ? lhs.imei < rhs.imei
                    : (!lhs.isUsed && rhs.isUsed)
            }
            return ascending ? ordered : !ordered
        }
    }

    // MARK: Grouping

    private static func group(
        _ devices: [Device],
        by groupBy: GroupBy,
        index: InventoryIndex
    ) -> QueryResult {
        guard groupBy != .none else {
            return QueryResult(
                groups: [DeviceGroup(
                    id: "all", title: "All", symbol: "list.bullet",
                    tint: Theme.accent, devices: devices
                )],
                total: devices.count,
                isGrouped: false
            )
        }

        // (sortKey, title, symbol, tint) per record, so sections can be ordered
        // meaningfully — capacity by size, status by pipeline stage — rather
        // than alphabetically by their titles.
        func descriptor(_ device: Device) -> (key: String, order: Int, title: String, symbol: String, tint: Color) {
            switch groupBy {
            case .none:
                return ("all", 0, "All", "list.bullet", Theme.accent)
            case .make:
                return (device.make.rawValue,
                        DeviceMake.allCases.firstIndex(of: device.make) ?? 0,
                        device.make.displayName, device.make.symbol, device.make.tint)
            case .model:
                return (device.catalogModel.map { "catalog:\(device.make.rawValue):\($0)" } ?? device.model.rawValue,
                        DeviceModel.allCases.firstIndex(of: device.model) ?? 0,
                        device.modelDisplayName, device.model.symbol, device.model.tint)
            case .availability:
                let bucket = device.availability
                return (bucket.rawValue,
                        Availability.allCases.firstIndex(of: bucket) ?? 0,
                        bucket.displayName, bucket.symbol, bucket.tint)
            case .assignee:
                let holder = device.displayAssignee
                // Unassigned last, so the real holders lead the section list.
                return (holder, device.isAssigned ? 0 : 1, holder,
                        device.isAssigned ? "person.fill" : "person.slash.fill",
                        device.isAssigned ? Theme.accent : Color.secondary)
            case .claim:
                guard let key = device.claimKey else {
                    return ("unclaimed", 1, "No Claim", "circle.dashed", Color.secondary)
                }
                return (key.displayName, 0, key.displayName,
                        "person.badge.shield.checkmark.fill", device.rewardState.tint)
            case .status:
                return (device.status.rawValue, device.status.stage,
                        device.status.displayName, device.status.symbol, device.status.tint)
            case .storage:
                return (device.storage.rawValue, device.storage.gigabytes,
                        device.storage.displayName, device.storage.symbol, device.storage.tint)
            case .color:
                return (device.color.rawValue,
                        DeviceColor.allCases.firstIndex(of: device.color) ?? 0,
                        device.color.displayName, device.color.symbol, device.color.tint)
            case .country:
                return (device.displayCountry, 0, device.displayCountry, "globe", Theme.accent)
            case .activation:
                return (device.activation.rawValue, device.activation == .active ? 0 : 1,
                        device.activation.displayName, device.activation.symbol,
                        device.activation.tint)
            case .lock:
                return (device.lock.rawValue, device.lock == .unlocked ? 0 : 1,
                        device.lock.displayName, device.lock.symbol, device.lock.tint)
            case .condition:
                return (device.isUsed ? "used" : "new", device.isUsed ? 1 : 0,
                        device.isUsed ? "Used" : "New",
                        device.isUsed ? "arrow.triangle.2.circlepath" : "sparkles",
                        device.isUsed ? Color.brown : Color.mint)
            case .health:
                let found = index.issues(for: device)
                if found.isEmpty {
                    return ("clean", 0, "Clean", "checkmark.seal.fill", Color.green)
                }
                if found.contains(where: \.isBlocking) {
                    return ("blocked", 2, "Blocked", "exclamationmark.octagon.fill", Color.red)
                }
                return ("attention", 1, "Needs Attention", "exclamationmark.triangle.fill", Color.orange)
            }
        }

        var buckets: [String: (order: Int, title: String, symbol: String, tint: Color, devices: [Device])] = [:]
        for device in devices {
            let spec = descriptor(device)
            buckets[spec.key, default: (spec.order, spec.title, spec.symbol, spec.tint, [])]
                .devices.append(device)
        }

        let groups = buckets
            .map { key, value in
                (order: value.order, group: DeviceGroup(
                    id: key, title: value.title, symbol: value.symbol,
                    tint: value.tint, devices: value.devices
                ))
            }
            // Country, holder and claim are free text with no natural order, so
            // they fall back to the biggest group first — otherwise the
            // section list is arbitrary. The `order` field still leads, which
            // is what keeps "Unassigned" and "No Claim" pinned to the bottom.
            .sorted {
                switch groupBy {
                case .country:
                    ($0.group.count, $1.group.title) > ($1.group.count, $0.group.title)
                case .assignee, .claim:
                    $0.order == $1.order
                        ? ($0.group.count, $1.group.title) > ($1.group.count, $0.group.title)
                        : $0.order < $1.order
                default:
                    ($0.order, $0.group.title) < ($1.order, $1.group.title)
                }
            }
            .map(\.group)

        return QueryResult(groups: groups, total: devices.count, isGrouped: true)
    }
}
