# Device Records

Device inventory for iOS and macOS — one SwiftUI target, native on both.
Backed by the [iRecord API](https://github.com/sundar-shrestha-dev/iRecord-api).

## What it does

Tracks iPhone/iPad units through a fulfillment pipeline and continuously audits
the data for duplicate IMEIs, failed checksums, blacklisted units, and missing
fields.

| | |
|---|---|
| **Search** | Full-text across every field, plus `field:value` scoping — `status:installed`, `carrier:at&t`, `imei:355`. Terms AND together, so each word narrows. Matches are highlighted in the IMEI. |
| **Filter** | 10 facets (model, status, capacity, finish, blacklist, activation, SIM lock, condition, country, data issue) with live counts. Values that would match nothing are disabled. |
| **Sort** | 8 fields, either direction, with labels in the field's own language — "Newest first", "Largest first" — rather than a bare ascending/descending toggle. |
| **Group** | 9 groupings with section headers and counts. Sections order meaningfully: capacity by size, status by pipeline stage. |
| **Export** | CSV or JSON, scoped to the current view / everything / flagged only, with a live preview. Share sheet on iOS, save panel on macOS. |
| **Health** | Per-record flags and a 0–100 score, computed on read so a fix un-flags itself everywhere. |
| **History** | Every change to a unit — who, when, and the field-level before/after — on the detail screen, plus an inventory-wide Activity log. |
| **Bulk actions** | Select any set of units and set a status, edit shared fields, mark used, claim, or move to the trash in one atomic call. |
| **Trash** | Deleting parks a unit server-side. Admins restore or permanently remove from *Recently Deleted*. |
| **Saved views** | Name the current search + filters + sort + grouping. Stored per account, so they follow you between iPhone and Mac. |
| **Billing cycles** | Dashboard card for lines due in the next two weeks or recently missed, with a matching sort. |
| **Auth** | Username/password with rotating refresh tokens in the Keychain; admin and standard roles. |

The query — search text, every facet, sort, and grouping — is one `Codable`
value, so it survives relaunches and is what a saved view stores.

## Sync

The first load pulls everything. After that a refresh sends the server's own
clock from the previous response back as `updated_since` and receives only the
rows that changed — trashed ones included, with `deleted_at` set, so the cache
drops them. `InventoryStore.merge` applies the delta; *Reload Everything* in
the Overview menu discards the cursor if the cache ever drifts.

The cursor is the server's clock rather than the phone's on purpose: a device
running a minute fast would otherwise ask for changes "since the future".

## Performance

`InventoryIndex` builds every derived fact in a single O(n) pass whenever the
records change: search haystacks, duplicate-IMEI detection, per-record issues,
counts, and all facet tallies.

This matters because the obvious implementation recomputes duplicate detection
*inside* the per-record issue check, making one "what's wrong with this list"
pass quadratic — and SwiftUI re-runs it on every body evaluation. Here views
read a cached index, and filtering is a single pass of O(1) set lookups.

## Build

```bash
open myDeviceRecords.xcodeproj

# or
xcodebuild build -scheme myDeviceRecords -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
xcodebuild build -scheme myDeviceRecords -destination 'platform=macOS'
xcodebuild test  -scheme myDeviceRecords -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

118 tests, no network or simulator UI required.

## macOS notes

- `myDeviceRecords/myDeviceRecords.entitlements` enables the App Sandbox plus
  `com.apple.security.network.client`. Without that second key a sandboxed Mac
  app cannot reach the API at all, and the failure is indistinguishable from
  the server being down.
- `Design/Platform.swift` holds the shims for iOS-only APIs (pasteboard, list
  style, toolbar placements, keyboard types, sheet detents, swipe actions).
  Add platform divergence there rather than scattering `#if os(iOS)`.

## App icon

```bash
swift Tools/GenerateAppIcon.swift      # from the repo root
```

Reads the same brand colours the app uses, so the icon can't drift from the UI.
Emits the iOS light/dark/tinted variants and the full macOS size ladder, all
without an alpha channel — App Store Connect rejects icons that carry one, and
only says so at upload time.

## Layout

```
myDeviceRecords/
  App/          entry point, root, tab shell
  Model/        Device, enums, IMEI, issues, DeviceEvent (audit), SavedView
  Data/         InventoryIndex, DeviceQuery + engine, store (sync, bulk, trash, views), persistence, CSV
  Networking/   API client, auth session, Keychain, endpoints
  Design/       theme, cross-platform shims
  Views/        dashboard, inventory, detail, form, health, auth, admin,
                activity log, trash, bulk edit, saved views
  Export/       CSV and JSON writers
```
