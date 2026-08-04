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

enum SortField: String, CaseIterable, Identifiable, Codable, Sendable {
    case dateAdded, model, status, capacity, imei, country, carrier, condition

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .dateAdded: "Date Added"
        case .model: "Model"
        case .status: "Status"
        case .capacity: "Capacity"
        case .imei: "IMEI"
        case .country: "Country"
        case .carrier: "Carrier"
        case .condition: "Condition"
        }
    }

    var symbol: String {
        switch self {
        case .dateAdded: "calendar"
        case .model: "iphone.gen3"
        case .status: "flag.fill"
        case .capacity: "internaldrive.fill"
        case .imei: "number"
        case .country: "globe"
        case .carrier: "antenna.radiowaves.left.and.right"
        case .condition: "sparkles"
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
        default: ascending ? "A → Z" : "Z → A"
        }
    }
}

// MARK: - Grouping

enum GroupBy: String, CaseIterable, Identifiable, Codable, Sendable {
    case none, model, status, storage, color, country, activation, lock, condition, health

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .none: "No Grouping"
        case .model: "Model"
        case .status: "Status"
        case .storage: "Capacity"
        case .color: "Finish"
        case .country: "Country"
        case .activation: "Activation"
        case .lock: "SIM Lock"
        case .condition: "Condition"
        case .health: "Health"
        }
    }

    var symbol: String {
        switch self {
        case .none: "list.bullet"
        case .model: "iphone.gen3"
        case .status: "flag.fill"
        case .storage: "internaldrive.fill"
        case .color: "paintpalette.fill"
        case .country: "globe"
        case .activation: "checkmark.seal.fill"
        case .lock: "lock.fill"
        case .condition: "sparkles"
        case .health: "heart.text.square.fill"
        }
    }
}

// MARK: - Condition

enum ConditionFilter: String, CaseIterable, Identifiable, Codable, Sendable {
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

// MARK: - Query

struct DeviceQuery: Codable, Equatable, Sendable {
    var searchText: String = ""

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

    var sort: SortField = .dateAdded
    var sortAscending = false
    var groupBy: GroupBy = .none

    // MARK: Facet state

    /// Number of active constraints, excluding the search text — drives the
    /// badge on the filter button.
    var activeFilterCount: Int {
        models.count + statuses.count + storages.count + colors.count
            + blacklists.count + locks.count + activations.count
            + countries.count + issues.count
            + (condition == .any ? 0 : 1)
            + (onlyFlagged ? 1 : 0)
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
    var summaryChips: [String] {
        var chips: [String] = []
        if !models.isEmpty { chips.append(label("Model", models.map(\.shortName))) }
        if !statuses.isEmpty { chips.append(label("Status", statuses.map(\.shortName))) }
        if !storages.isEmpty { chips.append(label("Capacity", storages.map(\.displayName))) }
        if !colors.isEmpty { chips.append(label("Finish", colors.map(\.displayName))) }
        if !blacklists.isEmpty { chips.append(label("Blacklist", blacklists.map(\.displayName))) }
        if !locks.isEmpty { chips.append(label("Lock", locks.map(\.displayName))) }
        if !activations.isEmpty { chips.append(label("Activation", activations.map(\.displayName))) }
        if !countries.isEmpty { chips.append(label("Country", Array(countries))) }
        if !issues.isEmpty { chips.append(label("Issue", issues.map(\.title))) }
        if condition != .any { chips.append("Condition: \(condition.displayName)") }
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
        case any, imei, model, status, carrier, country, note, storage, color

        var hint: String {
            switch self {
            case .any: "anything"
            case .imei: "IMEI"
            case .model: "model"
            case .status: "status"
            case .carrier: "carrier"
            case .country: "country"
            case .note: "note"
            case .storage: "capacity"
            case .color: "finish"
            }
        }
    }

    let scope: Scope
    let text: String

    static func parse(_ raw: String) -> [SearchTerm] {
        raw.lowercased()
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

    /// Whether this term matches a record. `haystack` is the precomputed
    /// all-fields blob; scoped terms bypass it and check one field.
    func matches(_ device: Device, haystack: String) -> Bool {
        switch scope {
        case .any:      haystack.contains(text)
        case .imei:     device.imei.contains(text) || device.formattedIMEI.lowercased().contains(text)
        case .model:    device.model.displayName.lowercased().contains(text)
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
        }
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
            case .model:
                ordered = lhs.model.displayName == rhs.model.displayName
                    ? lhs.imei < rhs.imei
                    : lhs.model.displayName < rhs.model.displayName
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
            case .model:
                return (device.model.rawValue,
                        DeviceModel.allCases.firstIndex(of: device.model) ?? 0,
                        device.model.displayName, device.model.symbol, device.model.tint)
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
            // Country has no natural order, so fall back to the biggest group
            // first — otherwise the section list is arbitrary.
            .sorted {
                groupBy == .country
                    ? ($0.group.count, $1.group.title) > ($1.group.count, $0.group.title)
                    : ($0.order, $0.group.title) < ($1.order, $1.group.title)
            }
            .map(\.group)

        return QueryResult(groups: groups, total: devices.count, isGrouped: true)
    }
}
