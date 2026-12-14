# Device Records

Device inventory for iOS and macOS — one SwiftUI target, native on both.
Backed by the [iRecord API](https://github.com/sundar-shrestha-dev/iRecord-api).

## What it does

Tracks iPhone/iPad units through a fulfillment pipeline and continuously audits
the data for duplicate IMEIs, failed checksums, blacklisted units, and missing
fields.

| | |
|---|---|
| **Search** | Full-text across every field, plus `field:value` scoping — `status:installed`, `carrier:at&t`, `imei:355`. Terms AND together, so each word narrows. Matches are highlighted in the IMEI. Find a unit by its line with `phone:` or by its SIM with `iccid:` (whole or part), or type the number as printed — `(972) 520-4786`, `+1 972 520 4786`, `8901 2600 0000 0000 177` — or scan an ICCID with the barcode button. |
| **Filter** | 10 facets (model, status, capacity, finish, blacklist, activation, SIM lock, condition, country, data issue) with live counts. Values that would match nothing are disabled. |
| **Sort** | 8 fields, either direction, with labels in the field's own language — "Newest first", "Largest first" — rather than a bare ascending/descending toggle. |
| **Group** | 9 groupings with section headers and counts. Sections order meaningfully: capacity by size, status by pipeline stage. |
| **Export** | CSV or JSON, scoped to the current view / everything / flagged only, with a live preview. Share sheet on iOS, save panel on macOS. |
| **Health** | Per-record flags and a 0–100 score, computed on read so a fix un-flags itself everywhere. |
| **History** | Every change to a unit — who, when, and the field-level before/after — on the detail screen, plus an inventory-wide Activity log. |
| **Tracking board** | A fourth tab holding the units somebody moved onto it, grouped by who is carrying them, with the IMEI, the line, the SIM and a one-line note on every row. Tracking a unit changes nothing else about it. |
| **Paid** | Whether a line is settled for the cycle it is in — per unit, per holder group (`3/5 paid`), and as a swipe. |
| **Bulk actions** | Select any set of units and set a status, edit shared fields, mark used, claim, or move to the trash in one atomic call. |
| **Trash** | Deleting parks a unit server-side. Admins restore or permanently remove from *Recently Deleted*. |
| **Saved views** | Name the current search + filters + sort + grouping. Stored per account, so they follow you between iPhone and Mac. |
| **Billing cycles** | Dashboard card for lines due in the next two weeks or recently missed, with a matching sort. |
| **Auth** | Username/password with rotating refresh tokens in the Keychain; admin and standard roles. |

The query — search text, every facet, sort, and grouping — is one `Codable`
value, so it survives relaunches and is what a saved view stores.

## iPhone 18 Pro, Pro Max and Duo

| Model | Finishes | Capacities |
|---|---|---|
| iPhone 18 Pro Max · 18 Pro | Black · Silver · Glacier · Burgundy | 256 GB – 2 TB |
| iPhone Duo | Star White · Night Sky | 256 GB – 2 TB |

The editor offers only the finishes and capacities a model actually ships in
(the per-model catalogue mirrors the API's `MODEL_FINISHES` / `MODEL_STORAGE`).
Changing the model keeps the pair coherent — an off-catalogue value moves to the
model's first option, and Black ⇄ Space Black swap across generations. A record
already holding an off-catalogue value keeps it and still shows it.

## Samsung Galaxy lineup

S25 Edge and FE, S26 FE, Z Fold7 / Flip7 / Flip7 FE and Z Fold8 / Fold8 Ultra /
Flip8 join the S25/S26 lines, each with its real finishes and capacities, so the
editor offers a finish for catalogued Samsung models too. Keeping this
vocabulary in step with the API matters: a model this build doesn't know
decodes as *Other*, and saving that record would write *other* back.

## IMEI record checks

Paid reports from imeicheck.net — blacklist, SIM lock, Find My, iCloud, carrier,
warranty — run from a unit's detail view. The request goes to our API, which
holds the provider key, stores every report in Postgres (`imei_checks`), and
hands back a report from the last 30 days instead of paying for it again
(**Reused**). Pick a service (the unit's make preselects one), run it, and read
the headline facts; *Show all fields* lists the raw payload.

Nothing on the record changes on its own. When a report disagrees with the
record's blacklist or SIM lock, admins get an **Apply** button that makes the
change through the ordinary edit, so it lands in the unit's history. The
server computes those suggestions, so the web and Apple apps always propose the
same thing. If the server has no provider key, the panel says so instead of
failing on every attempt.

The **IMEI Check** tab is the same feature without a record to start from, like
the web's `/imei-check` page. Type, paste or scan any IMEI or serial, whether
or not it is in the inventory, or an ICCID or mobile number (scan the SIM's
barcode, or type the line). A SIM or line is resolved to the unit carrying it
(you choose when several do), and the check runs on that unit's IMEI. The app
shows the unit (the report is saved to it) and what has already been asked
about it, before you pay again. **History** searches every stored check by
identifier, mobile number, ICCID, model, carrier or blacklist, has dedicated
mobile-number and ICCID filters that can be combined, filters by result and
service, and totals what the shown checks cost. Admins also get **Provider connection**, which tests the server's
key without charging and shows the outbound IP that the imeicheck.net
whitelist needs.

## Screen sizes and iPhone Duo

Layout follows the width a screen actually has, never the device type
(`Design/AdaptiveLayout.swift`). iPhone Duo is why. Folded, the app runs on the
5.4" cover display (about 466 × 678 pt, compact width). Open, it runs on the
7.6" inner display (about 951 × 669 pt, regular width and height), which still
reports the phone idiom while `UIScreen.main` keeps describing the cover
display. So the Overview and IMEI Check tabs switch to two columns when there
is room (Duo open, iPhone landscape, iPad) and keep their state across a
fold or unfold. The Duo puts its system bars on the trailing edge, so content
stays inside the safe area. Apps built with an SDK older than iOS 27.1 are
letterboxed on the Duo, so build with Xcode 27.1 or later.

## Tracking board

A unit gets on the board by being tracked from any row in the app — press and
hold in Inventory, or use the button on its record — and stays there until
somebody takes it off. It is deliberately not a status and not a filter:
`tracked_at` says who is watching a unit, where `status` and `reward_state` say
what the unit *is*, and the units worth watching are spread across every stage
the pipeline has.

The board groups by **assigned to**, because the question it answers is which
IMEIs and which lines one person is accountable for. Holders match
case-insensitively — `KS` and `ks` are one person — but are labelled with the
spelling the records carry, matching `GET /v1/devices/tracking` exactly;
`Unassigned` always sorts last, being a bucket rather than a person. Each
section header carries the counts, a `3/5 paid` badge, and the group's own
actions: settle the unpaid ones, clear paid, edit the note for everybody, or
untrack the lot. A bill covers a person's whole group, so that is the level the
action is usually wanted at.

**Paid** is whether a line is settled for the cycle it is in. It is stored on
the unit rather than on the board entry, so taking a unit off the board doesn't
erase that its bill was paid, and it is offered on any unit with a line —
tracked or not. Only the true state is drawn: an "Unpaid" badge on every row
would put a warning colour across the whole board and say nothing, since most
lines are unpaid most of the month.

`TrackingGroup.build` does the grouping locally from the records already in
memory, the way `ClaimGroup` does — a fetched board would go stale the moment
somebody tracks a unit from a row on screen. Both moves go through
`/v1/devices/tracking` and `/v1/devices/paid`, which record who did it and write
their own audit events; an ordinary edit never carries either field.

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

129 tests, no network or simulator UI required.

## Versions and releases

Xcode Cloud stamps the version on every build (`ci_scripts/ci_pre_xcodebuild.sh`): the major and
minor come from `MARKETING_VERSION`, and the patch and build number come from `CI_BUILD_NUMBER`.
So 1.2 shipping as build 57 is `1.2.57 (57)`. Account shows that next to the API's version. Every
request sends `X-Client-Version: ios/1.2.57 (57)`, or `macos/…`, so the API can list the builds
in use.

**Account → Releases** (admins) shows what is running now: this app, the API and the newest web
build the API has seen. It also lists every build that has called the API since its last deploy,
plus the release notes for this app (`Model/ReleaseNote.swift`) and the API (`GET /v1/releases`).

**Releasing:** run `Tools/bump-version.sh --bump-minor` and add the matching entry at the top of
`ReleaseNote.app` in the same commit. Notes are written per release line (`1.2`), since the patch
is whatever build number CI reaches. A test fails if the newest entry isn't the line being built.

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
  Data/         InventoryIndex, DeviceQuery + engine, ClaimGroup, TrackingGroup,
                store (sync, bulk, tracking, trash, views), persistence, CSV
  Networking/   API client, auth session, Keychain, endpoints
  Design/       theme, cross-platform shims
  Views/        dashboard, inventory, tracking board, detail, form, health,
                auth, admin, activity log, trash, bulk edit, saved views
  Export/       CSV and JSON writers
```
