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

    /// The server's clock at the last successful pull. Later refreshes ask
    /// only for what changed since — see `fetch()`.
    private var syncCursor: Date?

    /// Units in the server's trash. Loaded on demand by the Recently Deleted
    /// screen, not on every sync — it is admin-only and rarely looked at.
    private(set) var trash: [Device] = []

    /// This account's saved views, in the order they chose.
    private(set) var savedViews: [SavedView] = []

    // MARK: Lifecycle

    init(devices: [Device]? = nil) {
        if let devices {
            self.devices = devices
            self.hasLoadedFromServer = true
        } else {
            self.query = Persistence.loadQuery() ?? DeviceQuery()
            if let cached = Persistence.loadDevices() {
                self.devices = cached
                self.syncCursor = Persistence.loadSyncCursor()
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

    /// Pulls what changed since the last sync. Pass `full: true` to discard
    /// the cursor and reload every record — the escape hatch for a cache that
    /// has somehow drifted.
    func refresh(full: Bool = false) async { await fetch(full: full) }

    /// Incremental when a cursor exists, full otherwise.
    ///
    /// The cursor is the *server's* clock from the previous response, not this
    /// device's — a phone running a minute fast would otherwise ask for changes
    /// "since the future" and miss everything. Trashed units come back with
    /// `deletedAt` set and are dropped from the cache.
    private func fetch(full: Bool = false) async {
        sync = .loading
        do {
            let result: DeviceSync
            if !full, let cursor = syncCursor, !devices.isEmpty {
                result = try await InventoryAPI.fetchChanges(since: cursor)
                devices = Self.merge(devices, applying: result.items)
            } else {
                result = try await InventoryAPI.fetchAllDevices()
                devices = result.items.filter { !$0.isDeleted }
            }
            syncCursor = result.serverTime ?? syncCursor
            hasLoadedFromServer = true
            sync = .synced(Date())
            persist()
        } catch {
            let message = (error as? APIError)?.errorDescription ?? error.localizedDescription
            sync = .failed(message, usingCache: !devices.isEmpty)
        }
    }

    /// Applies a delta to the cached list: changed rows replace their cached
    /// copy, new rows are added, trashed rows are removed. Order is preserved
    /// for rows already present; new rows go to the front, newest first.
    nonisolated static func merge(_ current: [Device], applying changes: [Device]) -> [Device] {
        guard !changes.isEmpty else { return current }
        let deleted = Set(changes.filter(\.isDeleted).map(\.id))
        let changed = Dictionary(
            changes.filter { !$0.isDeleted }.map { ($0.id, $0) },
            uniquingKeysWith: { _, latest in latest }
        )

        var seen = Set<UUID>()
        var merged: [Device] = []
        for device in current where !deleted.contains(device.id) {
            merged.append(changed[device.id] ?? device)
            seen.insert(device.id)
        }
        let added = changed.values
            .filter { !seen.contains($0.id) }
            .sorted { $0.dateAdded > $1.dateAdded }
        return added + merged
    }

    /// Drops everything on sign-out, including the cache — the next account
    /// must not inherit the previous one's inventory.
    func reset() {
        devices = []
        trash = []
        savedViews = []
        syncCursor = nil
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
            // A unit in someone's hands on a live line is installed, whatever
            // the pipeline said before. Only stock still at intake is moved —
            // a claimed or blacklisted unit keeps its more specific status.
            if updated.status == .notInstalled || updated.status == .inProgress {
                updated.status = .installed
            }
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

    // MARK: Tracking board

    /// Move a set of units onto the tracking board, or take them off.
    ///
    /// Like the bulk operations, this is not applied optimistically: the server
    /// moves the whole set or none of it, and rows flipping and snapping back
    /// would misrepresent the one property that makes a batch worth having.
    ///
    /// Returns true when the move went through.
    @discardableResult
    func setTracked(
        _ selection: [Device],
        tracked: Bool,
        note: String = ""
    ) async -> Bool {
        guard !selection.isEmpty else { return false }
        do {
            absorb(try await InventoryAPI.setTracking(selection, tracked: tracked, note: note).items)
            return true
        } catch {
            report(error)
            return false
        }
    }

    // MARK: Billing

    /// Mark a set of units paid for the cycle they are in, or clear it.
    ///
    /// Not optimistic, for the same reason: a half-applied bill is worse than
    /// an unapplied one, because the obvious retry then double-marks the half
    /// that did land.
    ///
    /// Returns true when it went through.
    @discardableResult
    func setPaid(_ selection: [Device], paid: Bool, paidAt: Date? = nil) async -> Bool {
        guard !selection.isEmpty else { return false }
        do {
            absorb(try await InventoryAPI.setPaid(selection, paid: paid, paidAt: paidAt).items)
            return true
        } catch {
            report(error)
            return false
        }
    }

    // MARK: Bulk

    // Like reward claims, these are not applied optimistically: the server
    // moves the whole set or none of it, and four rows flipping and snapping
    // back would misrepresent the one property that makes a batch worth having.

    /// One status across a selection, atomically. Returns true on success.
    @discardableResult
    func setStatus(_ status: DeviceStatus, for selection: [Device]) async -> Bool {
        guard !selection.isEmpty else { return false }
        do {
            absorb(try await InventoryAPI.setStatus(status, for: selection).items)
            return true
        } catch {
            report(error)
            return false
        }
    }

    /// The same field values across a selection. `changes` uses wire names —
    /// see `BulkEditSheet` for what is offered.
    @discardableResult
    func update(_ selection: [Device], changes: [String: Any]) async -> Bool {
        guard !selection.isEmpty, !changes.isEmpty else { return false }
        do {
            absorb(try await InventoryAPI.update(selection, changes: changes).items)
            return true
        } catch {
            report(error)
            return false
        }
    }

    /// Moves a selection to the trash. Returns true on success.
    @discardableResult
    func delete(_ selection: [Device]) async -> Bool {
        guard !selection.isEmpty else { return false }
        do {
            let result = try await InventoryAPI.delete(selection)
            let gone = Set(result.items.map(\.id))
            devices.removeAll { gone.contains($0.id) }
            trash = result.items + trash.filter { !gone.contains($0.id) }
            persist()
            return true
        } catch {
            report(error)
            return false
        }
    }

    /// Replaces cached copies with the rows the server returned.
    private func absorb(_ saved: [Device]) {
        var updated = devices
        for row in saved {
            if let position = updated.firstIndex(where: { $0.id == row.id }) {
                updated[position] = row
            }
        }
        devices = updated
        persist()
    }

    // MARK: Trash

    func loadTrash() async {
        do {
            trash = try await InventoryAPI.fetchTrash()
        } catch {
            report(error)
        }
    }

    /// Brings a unit back exactly as it was.
    func restore(_ device: Device) async {
        do {
            let restored = try await InventoryAPI.restore(device)
            trash.removeAll { $0.id == device.id }
            devices.removeAll { $0.id == restored.id }
            devices.insert(restored, at: 0)
            persist()
        } catch {
            report(error)
        }
    }

    /// Irreversible. The unit's history stays on the server.
    func purge(_ device: Device) async {
        do {
            try await InventoryAPI.purge(device)
            trash.removeAll { $0.id == device.id }
        } catch {
            report(error)
        }
    }

    func emptyTrash() async {
        do {
            try await InventoryAPI.emptyTrash()
            trash = []
        } catch {
            report(error)
        }
    }

    // MARK: Saved views

    func loadSavedViews() async {
        do {
            savedViews = try await InventoryAPI.fetchViews()
        } catch {
            // Quietly: views are a convenience, and a failure here would
            // otherwise put a banner over an inventory that loaded fine.
        }
    }

    /// Saves the active query under a name. Returns false on a clash or failure.
    @discardableResult
    func saveCurrentView(named name: String) async -> Bool {
        let position = (savedViews.map(\.position).max() ?? -1) + 1
        do {
            let created = try await InventoryAPI.createView(name: name, query: query, position: position)
            savedViews.append(created)
            return true
        } catch {
            report(error)
            return false
        }
    }

    /// Restores a saved query, including its search text, sort and grouping.
    func apply(_ view: SavedView) {
        query = view.query
    }

    /// Overwrites a saved view's query with what is on screen now.
    func updateSavedView(_ view: SavedView) async {
        do {
            let saved = try await InventoryAPI.updateView(view, query: query)
            replace(saved)
        } catch {
            report(error)
        }
    }

    func rename(_ view: SavedView, to name: String) async {
        guard !name.trimmed.isEmpty, name.trimmed != view.name else { return }
        do {
            replace(try await InventoryAPI.updateView(view, name: name))
        } catch {
            report(error)
        }
    }

    func deleteSavedView(_ view: SavedView) async {
        do {
            try await InventoryAPI.deleteView(view)
            savedViews.removeAll { $0.id == view.id }
        } catch {
            report(error)
        }
    }

    private func replace(_ view: SavedView) {
        if let position = savedViews.firstIndex(where: { $0.id == view.id }) {
            savedViews[position] = view
        }
    }

    private func persist() {
        Persistence.saveDevices(devices)
        Persistence.saveSyncCursor(syncCursor)
    }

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
        UserDefaults.standard.removeObject(forKey: cursorKey)
        guard let devicesURL else { return }
        try? FileManager.default.removeItem(at: devicesURL)
    }

    // Sync cursor — stored beside the cache it describes, and cleared with it.
    // A cursor without its cache would make the next launch ask only for
    // recent changes against an empty list.

    private static let cursorKey = "inventory.syncCursor.v1"

    static func loadSyncCursor() -> Date? {
        UserDefaults.standard.object(forKey: cursorKey) as? Date
    }

    static func saveSyncCursor(_ cursor: Date?) {
        if let cursor {
            UserDefaults.standard.set(cursor, forKey: cursorKey)
        } else {
            UserDefaults.standard.removeObject(forKey: cursorKey)
        }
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
