//
//  TrackingGroup.swift
//  myDeviceRecords
//
//  The tracking board, grouped by who is carrying the units on it.
//
//  Mirrors the grouping `GET /v1/devices/tracking` applies, including the
//  case-insensitive holder match and the name of the group for units nobody is
//  carrying — the two must agree, or the same board reads differently in the
//  app than it does anywhere else.
//
//  Derived locally rather than fetched, like ClaimGroup: the app already holds
//  every record, the grouping is pure logic, and a fetched board would go stale
//  the moment somebody tracks a unit from a row on screen.
//

import Foundation

/// What the board calls the group of units nobody is carrying.
nonisolated let unassignedHolder = "Unassigned"

nonisolated struct TrackingGroup: Identifiable, Hashable, Sendable {
    /// Case-folded holder — the identity. Two spellings of one name are one
    /// person, and one group.
    let key: String
    /// The spelling the records actually carry, or `unassignedHolder`.
    let holder: String
    /// Newest onto the board first: the unit added this morning is the one
    /// being looked for, not one from March.
    let devices: [Device]

    var id: String { key }

    var count: Int { devices.count }

    /// Units in this group carrying a line at all.
    var withLine: [Device] { devices.filter(\.hasLine) }

    /// Distinct numbers, not handsets: two units sharing a line is one line,
    /// which is worth seeing rather than double-counting.
    var distinctLines: Int { Set(withLine.map(\.phoneNumber.trimmed)).count }

    /// Units whose line is settled for the cycle it is in.
    var paid: [Device] { devices.filter(\.isPaid) }

    /// Units still to settle. The group's own action works on exactly these —
    /// re-paying the ones already marked would move their timestamps for no
    /// reason.
    var unpaid: [Device] { devices.filter { !$0.isPaid } }

    /// Whether everything with a line in this group has been settled.
    var isSettled: Bool { !withLine.isEmpty && paid.count >= withLine.count }

    /// Most recent move onto the board here — what the board orders by, so the
    /// group somebody just filled sits at the top.
    var latestTrackedAt: Date? { devices.compactMap(\.trackedAt).max() }

    /// Whether this is the bucket for unheld units rather than a person.
    var isUnassigned: Bool { holder == unassignedHolder }

    // MARK: Building

    /// Group everything on the board by holder.
    ///
    /// Units that are not tracked are excluded — the board holds only what
    /// somebody moved onto it. `Unassigned` always sorts last however the rest
    /// are ordered: it is a bucket, not a person, and letting it head the board
    /// buries the people.
    static func build(from devices: [Device], order: Order = .recent) -> [TrackingGroup] {
        var grouped: [String: [Device]] = [:]
        var labels: [String: String] = [:]

        for device in devices where device.isTracked {
            let holder = device.assignedTo.trimmed
            let key = holder.lowercased()
            grouped[key, default: []].append(device)
            if labels[key] == nil { labels[key] = holder.isEmpty ? unassignedHolder : holder }
        }

        let built = grouped.map { key, members in
            TrackingGroup(
                key: key,
                holder: labels[key] ?? unassignedHolder,
                devices: members.sorted {
                    ($0.trackedAt ?? .distantPast) > ($1.trackedAt ?? .distantPast)
                }
            )
        }

        return built.sorted { lhs, rhs in
            if lhs.isUnassigned != rhs.isUnassigned { return rhs.isUnassigned }
            switch order {
            case .recent:
                let lhsStamp = lhs.latestTrackedAt ?? .distantPast
                let rhsStamp = rhs.latestTrackedAt ?? .distantPast
                if lhsStamp != rhsStamp { return lhsStamp > rhsStamp }
            case .size:
                if lhs.count != rhs.count { return lhs.count > rhs.count }
            case .name:
                break
            }
            return lhs.holder.lowercased() < rhs.holder.lowercased()
        }
    }

    /// How the holder groups are ordered.
    ///
    /// `recent` leads because the board is a working surface, but a long-lived
    /// board gets read by name, and a triage pass wants the biggest pile first.
    nonisolated enum Order: String, CaseIterable, Identifiable, Sendable {
        case recent, name, size

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .recent: "Recently tracked"
            case .name: "Holder name"
            case .size: "Most units"
            }
        }

        var symbol: String {
            switch self {
            case .recent: "clock"
            case .name: "textformat.abc"
            case .size: "number"
            }
        }
    }
}
