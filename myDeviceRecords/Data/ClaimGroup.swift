//
//  ClaimGroup.swift
//  myDeviceRecords
//
//  Reward claims, grouped by the person they belong to.
//
//  Mirrors app/services/availability.py. Derived locally rather than fetched:
//  the app already holds the whole inventory, the grouping is pure logic, and
//  the server's /insights/claim-groups defaults to one manufacturer with no
//  working way to ask for all of them.
//

import Foundation

nonisolated struct ClaimGroup: Identifiable, Hashable, Sendable {
    let key: ClaimKey
    let devices: [Device]

    var id: String { "\(key.claimedBy)\u{241F}\(key.claimReference)" }

    var claimedBy: String { key.claimedBy }
    var claimReference: String { key.claimReference }
    var displayName: String { key.displayName }

    var size: Int { devices.count }
    var expectedSize: Int { claimGroupSize }
    var isComplete: Bool { size == claimGroupSize }

    /// `claimed` once every unit in it is claimed, else `reserved`.
    var state: RewardState {
        devices.allSatisfy { $0.rewardState == .claimed } ? .claimed : .reserved
    }

    /// Units in the group that can no longer be used.
    ///
    /// A unit going blacklisted *after* being counted toward a claim is the
    /// case worth catching: the group still looks like four, but it isn't.
    var blocked: [Device] {
        devices.filter { $0.availability.isIneligible }
    }

    /// The most recent claim timestamp in the group, if any.
    var claimedAt: Date? {
        devices.compactMap(\.claimedAt).max()
    }

    /// Why this group needs a human, or "" when it doesn't.
    var note: String {
        let blockedCount = blocked.count
        if blockedCount > 0 {
            let unit = blockedCount == 1 ? "unit" : "units"
            return "\(blockedCount) \(unit) in this claim can no longer be used"
        }
        if size < claimGroupSize {
            return "Needs \(claimGroupSize - size) more to reach \(claimGroupSize)"
        }
        if size > claimGroupSize {
            return "\(size) units against a claim that normally takes \(claimGroupSize)"
        }
        return ""
    }

    var needsAttention: Bool { !note.isEmpty }

    // MARK: Building

    /// Group claimed and reserved units by who they are claimed for.
    ///
    /// Free units are excluded — they belong to nobody yet. Sorted so the
    /// groups that need attention come first, since those are the only ones
    /// anybody has to act on.
    static func build(from devices: [Device]) -> [ClaimGroup] {
        var grouped: [ClaimKey: [Device]] = [:]
        for device in devices {
            guard let key = device.claimKey else { continue }
            grouped[key, default: []].append(device)
        }

        return grouped
            .map { ClaimGroup(key: $0.key, devices: $0.value) }
            .sorted { lhs, rhs in
                let lhsUrgent = lhs.needsAttention
                let rhsUrgent = rhs.needsAttention
                if lhsUrgent != rhsUrgent { return lhsUrgent }
                let lhsName = lhs.claimedBy.lowercased()
                let rhsName = rhs.claimedBy.lowercased()
                if lhsName != rhsName { return lhsName < rhsName }
                return lhs.claimReference < rhs.claimReference
            }
    }
}
