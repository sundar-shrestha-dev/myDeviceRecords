//
//  InventoryStore.swift
//  myDeviceRecords
//
//  Single source of truth: records, their derived index, and the active query.
//

import Observation
import SwiftUI

@MainActor
@Observable
final class InventoryStore {

    // MARK: State

    private(set) var devices: [Device] = [] {
        didSet { rebuildIndex() }
    }

    /// All derived facts. Rebuilt exactly once per mutation rather than being
    /// recomputed by every view that reads it.
    private(set) var index: InventoryIndex = .empty

    /// Result of applying `query` to `index`. Cached so that a body evaluation
    /// triggered by something unrelated doesn't re-run filtering and sorting.
    private(set) var results: QueryResult = .empty

    var query: DeviceQuery = DeviceQuery() {
        didSet {
            guard query != oldValue else { return }
            runQuery()
            Persistence.saveQuery(query)
        }
    }

    enum SyncState: Equatable {
        case idle
        case loading
        case synced(Date)
        case failed(String, usingCache: Bool)

        var isLoading: Bool { self == .loading }
    }

    private(set) var sync: SyncState = .idle
    private(set) var hasLoadedFromServer = false
    var lastError: String?

    // MARK: Lifecycle

    init(devices: [Device]? = nil) {
        if let devices {
            self.devices = devices
            self.hasLoadedFromServer = true
        } else {
            self.query = Persistence.loadQuery() ?? DeviceQuery()
            if let cached = Persistence.loadDevices() {
                self.devices = cached
            }
        }
        rebuildIndex()
    }

    /// Preview/test convenience — bundled sample data, no network or disk.
    static func preview() -> InventoryStore {
        InventoryStore(devices: SampleData.devices())
    }

    private func rebuildIndex() {
        index = InventoryIndex(devices: devices)
        runQuery()
    }

    private func runQuery() {
        results = QueryEngine.run(query, on: index)
    }

    // MARK: Loading

    func load() async {
        guard !sync.isLoading, !hasLoadedFromServer else { return }
        await fetch()
    }

    func refresh() async { await fetch() }

    private func fetch() async {
        sync = .loading
        do {
            let fetched = try await InventoryAPI.fetchAllDevices()
            devices = fetched
            hasLoadedFromServer = true
            sync = .synced(Date())
            Persistence.saveDevices(fetched)
        } catch {
            let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
            sync = .failed(message, usingCache: !devices.isEmpty)
        }
    }

    /// Drops everything on sign-out, including the cache — the next account
    /// must not inherit the previous one's inventory.
    func reset() {
        devices = []
        hasLoadedFromServer = false
        sync = .idle
        lastError = nil
        query.clearAll()
        Persistence.clearDevices()
    }

    // MARK: Mutations

    // Each mutation applies locally first so the UI responds instantly, then
    // goes to the server and rolls back on failure. Leaving a phantom edit on
    // screen that silently vanishes at the next refresh is the worse outcome.

    func add(_ device: Device) async {
        devices.insert(device, at: 0)
        do {
            let saved = try await InventoryAPI.create(device)
            if let position = devices.firstIndex(where: { $0.id == device.id }) {
                devices[position] = saved
            }
            persist()
        } catch {
            devices.removeAll { $0.id == device.id }
            report(error)
        }
    }

    func update(_ device: Device) async {
        guard let position = devices.firstIndex(where: { $0.id == device.id }) else { return }
        let previous = devices[position]
        devices[position] = device
        do {
            devices[position] = try await InventoryAPI.update(device)
            persist()
        } catch {
            devices[position] = previous
            report(error)
        }
    }

    func delete(_ device: Device) async {
        guard let position = devices.firstIndex(where: { $0.id == device.id }) else { return }
        let previous = devices[position]
        devices.remove(at: position)
        do {
            try await InventoryAPI.delete(device)
            persist()
        } catch {
            devices.insert(previous, at: min(position, devices.count))
            report(error)
        }
    }

    func setStatus(_ status: DeviceStatus, for device: Device) async {
        guard let position = devices.firstIndex(where: { $0.id == device.id }) else { return }
        let previous = devices[position]

        devices[position].status = status
        if status == .blacklisted { devices[position].blacklist = .blacklisted }

        do {
            devices[position] = try await InventoryAPI.setStatus(status, for: device)
            persist()
        } catch {
            devices[position] = previous
            report(error)
        }
    }

    /// Puts a set of units into service: used, on a line, in someone's hands.
    ///
    /// Rolled back wholesale rather than per unit — a partial result would
    /// leave half a batch looking deployed with nothing saying which half, and
    /// re-running it would be guesswork.
    ///
    /// Returns true when every unit went through.
    @discardableResult
    func markUsed(
        _ selection: [Device],
        phoneNumber: String,
        assignedTo: String
    ) async -> Bool {
        guard !selection.isEmpty else { return false }
        let previous = devices
        let stamp = Date()

        func applied(_ device: Device) -> Device {
            var updated = device
            updated.isUsed = true
            updated.phoneNumber = phoneNumber
            updated.assignedTo = assignedTo
            // Only stamped the first time: re-marking a unit already in service
            // must not move the date it went out.
            if updated.usedAt == nil { updated.usedAt = stamp }
            return updated
        }

        // Resolved against current state rather than the caller's snapshot: the
        // rows came from a list that may have refreshed while the sheet was
        // open, and a PATCH built from the stale copy would write back every
        // other field as it looked then.
        let ids = Set(selection.map(\.id))
        let targets = devices.filter { ids.contains($0.id) }.map(applied)
        guard !targets.isEmpty else { return false }

        for target in targets {
            if let position = devices.firstIndex(where: { $0.id == target.id }) {
                devices[position] = target
            }
        }

        do {
            for target in targets {
                let saved = try await InventoryAPI.update(target)
                if let position = devices.firstIndex(where: { $0.id == saved.id }) {
                    devices[position] = saved
                }
            }
            persist()
            return true
        } catch {
            devices = previous
            report(error)
            return false
        }
    }

    // MARK: Reward claims

    /// Reserve, claim, or release a set of units in one call.
    ///
    /// Unlike the other mutations this one is *not* applied optimistically. A
    /// claim is all-or-nothing on the server — it refuses the whole set if any
    /// unit in it is blacklisted or non-US — so showing four units as claimed
    /// and then snapping them back would misrepresent the one operation whose
    /// atomicity is the entire point.
    ///
    /// Returns true when the claim went through.
    @discardableResult
    func setRewardState(
        _ state: RewardState,
        for selection: [Device],
        claimedBy: String = "",
        claimReference: String = "",
        claimedAt: Date? = nil
    ) async -> Bool {
        guard !selection.isEmpty else { return false }

        do {
            let result = try await InventoryAPI.setRewardState(
                state,
                for: selection,
                claimedBy: claimedBy,
                claimReference: claimReference,
                claimedAt: claimedAt
            )
            var updated = devices
            for saved in result.items {
                if let position = updated.firstIndex(where: { $0.id == saved.id }) {
                    updated[position] = saved
                }
            }
            devices = updated
            persist()
            return true
        } catch {
            report(error)
            return false
        }
    }

    /// Moves a unit one step along the pipeline — backs swipe and menu actions.
    func advance(_ device: Device) async {
        let next: DeviceStatus = switch device.status {
        case .notInstalled: .inProgress
        case .inProgress: .installed
        default: .notInstalled
        }
        await setStatus(next, for: device)
    }

    private func persist() { Persistence.saveDevices(devices) }

    private func report(_ error: Error) {
        lastError = (error as? APIError)?.errorDescription ?? error.localizedDescription
    }

    func clearError() { lastError = nil }

    // MARK: Convenience for views

    func issues(for device: Device) -> [DeviceIssue] { index.issues(for: device) }

    var total: Int { index.total }
    var healthScore: Int { index.healthScore }
    var flaggedDevices: [Device] { index.flaggedDevices }
    var claimGroups: [ClaimGroup] { index.claimGroups }

    /// Applies a filter preset and jumps the list to it.
    func focus(_ configure: (inout DeviceQuery) -> Void) {
        var updated = query
        updated.clearFilters()
        updated.searchText = ""
        configure(&updated)
        query = updated
    }
}

// MARK: - Persistence

enum Persistence {
    private static let devicesFile = "inventory.json"
    private static let queryKey = "inventory.query.v1"

    private static var directory: URL? {
        try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask,
            appropriateFor: nil, create: true
        )
    }

    private static var devicesURL: URL? {
        directory?.appendingPathComponent(devicesFile)
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    // Devices — cached to disk so the app is usable offline.

    static func loadDevices() -> [Device]? {
        guard let devicesURL, let data = try? Data(contentsOf: devicesURL),
              let devices = try? decoder.decode([Device].self, from: data),
              !devices.isEmpty else { return nil }
        return devices
    }

    static func saveDevices(_ devices: [Device]) {
        guard let devicesURL, let data = try? encoder.encode(devices) else { return }
        try? data.write(to: devicesURL, options: .atomic)
    }

    static func clearDevices() {
        guard let devicesURL else { return }
        try? FileManager.default.removeItem(at: devicesURL)
    }

    // Query — small enough for UserDefaults, and restoring the user's sort and
    // grouping across launches is the whole point of making it Codable.

    static func loadQuery() -> DeviceQuery? {
        guard let data = UserDefaults.standard.data(forKey: queryKey) else { return nil }
        return try? JSONDecoder().decode(DeviceQuery.self, from: data)
    }

    static func saveQuery(_ query: DeviceQuery) {
        guard let data = try? JSONEncoder().encode(query) else { return }
        UserDefaults.standard.set(data, forKey: queryKey)
    }
}
