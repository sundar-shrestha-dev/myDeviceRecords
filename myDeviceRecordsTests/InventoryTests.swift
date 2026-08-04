//
//  InventoryTests.swift
//  myDeviceRecordsTests
//
//  Pure-logic tests: no network, no simulator UI. Fast enough to run on
//  every push.
//

import Foundation
import Testing

@testable import myDeviceRecords

// MARK: - Fixtures

private func makeDevice(
    imei: String = "351687741460108",
    model: DeviceModel = .iPhone17ProMax,
    status: DeviceStatus = .notInstalled,
    storage: StorageTier = .gb256,
    color: DeviceColor = .blue,
    blacklist: BlacklistState = .clean,
    lock: LockState = .unlocked,
    activation: Activation = .active,
    country: String = "USA",
    carrier: String = "",
    remark: String = "",
    used: Bool = false,
    daysAgo: Double = 0
) -> Device {
    Device(
        imei: imei, model: model, activation: activation, blacklist: blacklist,
        storage: storage, color: color, country: country, isUsed: used,
        lock: lock, status: status, carrier: carrier, remark: remark,
        dateAdded: Date(timeIntervalSince1970: 1_700_000_000 - daysAgo * 86_400)
    )
}

// MARK: - IMEI

@Suite("IMEI")
struct IMEITests {

    @Test("Accepts a real 15-digit IMEI")
    func acceptsValid() {
        #expect(IMEI.isValid("351687741460108"))
    }

    @Test("Rejects a transposed digit via the Luhn checksum")
    func rejectsTransposed() {
        #expect(!IMEI.isValid("351687741460180"))
    }

    @Test("Reports the digit count for a short IMEI")
    func reportsLength() {
        // This 14-digit value is genuinely present in the source spreadsheet.
        #expect(IMEI.validate("35235570060728") == .wrongLength(14))
    }

    @Test("Treats empty as empty rather than invalid")
    func handlesEmpty() {
        #expect(IMEI.validate("") == .empty)
    }

    @Test("Ignores separators")
    func ignoresSeparators() {
        #expect(IMEI.normalize("35-168774 146010/8") == "351687741460108")
        #expect(IMEI.isValid("35 168774 146010 8"))
    }

    @Test("Formats 15 digits as 2-6-6-1 blocks")
    func formats() {
        #expect(makeDevice().formattedIMEI == "35 168774 146010 8")
    }

    @Test("Leaves a malformed IMEI unformatted rather than mangling it")
    func leavesShortAlone() {
        #expect(makeDevice(imei: "35235570060728").formattedIMEI == "35235570060728")
    }
}

// MARK: - Wire format

@Suite("API wire format")
struct WireFormatTests {

    // These raw values are a contract with the server. If one drifts without
    // the API changing too, every record silently fails to decode.
    @Test("Enum raw values match the API")
    func rawValues() {
        #expect(DeviceModel.iPhone17ProMax.rawValue == "iphone_17_pro_max")
        #expect(DeviceModel.iPadPro11M5.rawValue == "ipad_pro_11_m5")
        #expect(DeviceStatus.claimedTMobile.rawValue == "claimed_tmobile")
        #expect(StorageTier.tb2.rawValue == "tb_2")
        #expect(DeviceColor.spaceBlack.rawValue == "space_black")
        #expect(Activation.nonActive.rawValue == "non_active")
        #expect(DeviceIssue.duplicateIMEI.rawValue == "duplicate_imei")
    }

    @Test("Decodes a payload exactly as the API sends it")
    func decodes() throws {
        // Copied verbatim from GET /v1/devices, including the six fractional
        // second digits that Swift's .iso8601 strategy rejects outright.
        let json = """
        {
          "model": "ipad_pro_m5", "activation": "non_active", "blacklist": "unknown",
          "storage": "tb_2", "color": "space_black", "lock_state": "locked",
          "status": "claimed_att", "country": "UK", "carrier": "AT&T",
          "remark": "note", "is_used": true,
          "id": "7AE4F459-F3E7-4F12-A763-DA3A45F510C0",
          "imei": "351205742569858",
          "date_added": "2026-07-31T22:12:00.098876Z"
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let plain = ISO8601DateFormatter()
            plain.formatOptions = [.withInternetDateTime]
            guard let date = fractional.date(from: raw) ?? plain.date(from: raw) else {
                throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: raw))
            }
            return date
        }

        let device = try decoder.decode(Device.self, from: json)
        #expect(device.model == .iPadProM5)
        #expect(device.lock == .locked)
        #expect(device.status == .claimedATT)
        #expect(device.isUsed)
        #expect(device.storage == .tb2)
    }

    @Test("Write payload uses snake_case keys and omits server-owned fields")
    func writePayload() {
        let payload = makeDevice(storage: .tb1, lock: .locked).writePayload
        #expect(payload["lock_state"] as? String == "locked")
        #expect(payload["storage"] as? String == "tb_1")
        #expect(payload["is_used"] as? Bool == false)
        #expect(payload["id"] == nil)
    }

    @Test("Blank country never reaches the server as an empty string")
    func blankCountry() {
        #expect(makeDevice(country: "  ").writePayload["country"] as? String == "Unknown")
    }
}

// MARK: - Normalization

@Suite("Spreadsheet normalization")
struct NormalizationTests {

    @Test("Parses model shorthand")
    func models() {
        #expect(DeviceModel.parse("17 PM") == .iPhone17ProMax)
        #expect(DeviceModel.parse("17 P") == .iPhone17Pro)
        #expect(DeviceModel.parse("iPad Pro 11 M5") == .iPadPro11M5)
        #expect(DeviceModel.parse("iPad Pro M5") == .iPadProM5)
        #expect(DeviceModel.parse("nonsense") == .other)
    }

    @Test("Absorbs inconsistent status spacing")
    func statuses() {
        // The sheet writes these two differently.
        #expect(DeviceStatus.parse("Claimed -T-mobile") == .claimedTMobile)
        #expect(DeviceStatus.parse("Claimed - AT&T") == .claimedATT)
        #expect(DeviceStatus.parse("Not-Installed") == .notInstalled)
        #expect(DeviceStatus.parse("In-Progress") == .inProgress)
    }

    @Test("SBLK and Space Black are the same finish")
    func colors() {
        #expect(DeviceColor.parse("SBLK") == .spaceBlack)
        #expect(DeviceColor.parse("Space Black") == .spaceBlack)
    }

    @Test("CRLF input does not collapse into one row")
    func crlf() {
        // Guards the bug that broke the original importer: in Swift "\r\n" is a
        // single grapheme cluster, so matching on "\n" silently parses the
        // whole file as one row.
        let csv = "IMEI,Model,Status\r\n351687741460108,17 PM,Installed\r\n357431264701539,17 PM,Installed\r\n"
        let devices = CSVReader.devices(from: csv)
        #expect(devices.count == 2)
        #expect(devices[0].imei == "351687741460108")
    }

    @Test("Quoted field containing a comma survives")
    func quoted() {
        let csv = "IMEI,Model,Remark\r\n351687741460108,17 PM,\"shipped to Sydney, urgent\"\r\n"
        let devices = CSVReader.devices(from: csv)
        #expect(devices.first?.remark == "shipped to Sydney, urgent")
    }
}

// MARK: - Index

@Suite("Inventory index")
struct IndexTests {

    @Test("A clean record carries no flags and scores 100")
    func clean() {
        let index = InventoryIndex(devices: [makeDevice()])
        #expect(index.issues(for: index.devices[0]).isEmpty)
        #expect(index.healthScore == 100)
    }

    @Test("Repeated IMEIs are flagged on every copy")
    func duplicates() {
        let index = InventoryIndex(devices: [makeDevice(), makeDevice()])
        #expect(index.duplicateIMEIs.count == 1)
        for device in index.devices {
            #expect(index.issues(for: device).contains(.duplicateIMEI))
        }
    }

    @Test("Detects each issue type")
    func issueTypes() {
        let index = InventoryIndex(devices: [
            makeDevice(imei: "35235570060728"),                       // 14 digits
            makeDevice(imei: "357431264701539", blacklist: .blacklisted),
            makeDevice(imei: "355190204867956", blacklist: .unknown),
            makeDevice(imei: "353621718999143", remark: "DO NOT USE !"),
            makeDevice(imei: "358419944925460", country: ""),
        ])
        #expect(index.issueCounts[.invalidIMEI] == 1)
        #expect(index.issueCounts[.blacklisted] == 1)
        #expect(index.issueCounts[.unverified] == 1)
        #expect(index.issueCounts[.doNotUse] == 1)
        #expect(index.issueCounts[.missingCountry] == 1)
    }

    @Test("Health score measures the rate of problems, not the raw count")
    func healthIsARate() {
        // Same number of bad records, very different denominators. A count-based
        // score would rank these equally.
        let bad = makeDevice(imei: "1", blacklist: .blacklisted)
        let good = { (n: Int) in makeDevice(imei: "35168774146010\(n)") }

        let small = InventoryIndex(devices: [bad, good(8)])
        let large = InventoryIndex(devices: [bad] + (0..<20).map { _ in good(8) })
        #expect(large.healthScore > small.healthScore)
        #expect((0...100).contains(small.healthScore))
    }

    @Test("Counts and deployment rate agree with the records")
    func counts() {
        let index = InventoryIndex(devices: [
            makeDevice(status: .installed),
            makeDevice(imei: "357431264701539", status: .notInstalled),
            makeDevice(imei: "355190204867956", status: .claimedATT),
            makeDevice(imei: "353621718999143", status: .notInstalled, blacklist: .blacklisted),
        ])
        #expect(index.total == 4)
        #expect(index.installedCount == 1)
        #expect(index.claimedCount == 1)
        #expect(index.notInstalledCount == 2)
        // Blacklisted units aren't "available" even though they're uninstalled.
        #expect(index.availableCount == 1)
        #expect(index.deploymentRate == 0.5)
    }

    @Test("Flagged records sort worst-first")
    func flaggedOrder() {
        let index = InventoryIndex(devices: [
            makeDevice(imei: "357431264701539", country: "Unknown"),
            makeDevice(imei: "355190204867956", blacklist: .blacklisted),
        ])
        #expect(index.flaggedDevices.first?.blacklist == .blacklisted)
    }
}

// MARK: - Query engine

@Suite("Query engine")
struct QueryTests {

    private var index: InventoryIndex {
        InventoryIndex(devices: [
            makeDevice(imei: "351687741460108", model: .iPhone17ProMax, status: .installed,
                       storage: .tb1, carrier: "AT&T", daysAgo: 1),
            makeDevice(imei: "357431264701539", model: .iPadProM5, status: .notInstalled,
                       storage: .gb256, country: "UK", remark: "Verizon issue", daysAgo: 5),
            makeDevice(imei: "355190204867956", model: .iPhone17ProMax, status: .claimedATT,
                       storage: .tb2, color: .orange, used: true, daysAgo: 3),
        ])
    }

    @Test("Plain search matches across fields")
    func plainSearch() {
        var query = DeviceQuery()
        // Only one record mentions Verizon, and only in its note.
        query.searchText = "verizon"
        #expect(QueryEngine.run(query, on: index).total == 1)

        // "AT&T" appears as one record's carrier and as another's status label
        // ("Claimed · AT&T"), so an unscoped search legitimately matches both.
        // Narrowing to the field the user meant is what scoping is for.
        query.searchText = "at&t"
        #expect(QueryEngine.run(query, on: index).total == 2)

        query.searchText = "carrier:at&t"
        #expect(QueryEngine.run(query, on: index).total == 1)
    }

    @Test("Search matches the spaced IMEI a user actually sees")
    func formattedIMEISearch() {
        var query = DeviceQuery()
        query.searchText = "35 168774"
        #expect(QueryEngine.run(query, on: index).total == 1)
    }

    @Test("Multiple terms narrow rather than widen")
    func termsAreAnded() {
        var query = DeviceQuery()
        query.searchText = "ipad"
        #expect(QueryEngine.run(query, on: index).total == 1)
        query.searchText = "ipad iphone"
        #expect(QueryEngine.run(query, on: index).total == 0)
    }

    @Test("Scoped search restricts to one field")
    func scopedSearch() {
        var query = DeviceQuery()
        // "installed" appears inside "Not Installed" too, so an unscoped search
        // would match both; the scope must not change that, but the field must.
        query.searchText = "carrier:at&t"
        #expect(QueryEngine.run(query, on: index).total == 1)

        query.searchText = "country:uk"
        #expect(QueryEngine.run(query, on: index).total == 1)

        query.searchText = "carrier:uk"
        #expect(QueryEngine.run(query, on: index).total == 0)
    }

    @Test("A colon that isn't a scope is treated as literal text")
    func unknownScope() {
        var query = DeviceQuery()
        query.searchText = "nonsense:value"
        #expect(QueryEngine.run(query, on: index).total == 0)
    }

    @Test("Facets AND together, values inside one facet OR")
    func facets() {
        var query = DeviceQuery()
        query.models = [.iPhone17ProMax]
        #expect(QueryEngine.run(query, on: index).total == 2)

        query.storages = [.tb1]
        #expect(QueryEngine.run(query, on: index).total == 1)

        query.storages = [.tb1, .tb2]
        #expect(QueryEngine.run(query, on: index).total == 2)
    }

    @Test("Condition filter separates new from used")
    func condition() {
        var query = DeviceQuery()
        query.condition = .used
        #expect(QueryEngine.run(query, on: index).total == 1)
        query.condition = .new
        #expect(QueryEngine.run(query, on: index).total == 2)
    }

    @Test("Sorting honours field and direction")
    func sorting() {
        var query = DeviceQuery()
        query.sort = .capacity
        query.sortAscending = false
        #expect(QueryEngine.run(query, on: index).allDevices.first?.storage == .tb2)

        query.sortAscending = true
        #expect(QueryEngine.run(query, on: index).allDevices.first?.storage == .gb256)
    }

    @Test("Newest-first is the default and actually newest-first")
    func defaultSort() {
        let devices = QueryEngine.run(DeviceQuery(), on: index).allDevices
        #expect(devices.first?.imei == "351687741460108")
    }

    @Test("Blank carriers sort last, not first")
    func carrierSort() {
        var query = DeviceQuery()
        query.sort = .carrier
        query.sortAscending = true
        // Only one record has a carrier; it must lead rather than be buried
        // under the empty strings.
        #expect(QueryEngine.run(query, on: index).allDevices.first?.carrier == "AT&T")
    }

    @Test("Ungrouped results come back as a single section")
    func ungrouped() {
        let result = QueryEngine.run(DeviceQuery(), on: index)
        #expect(!result.isGrouped)
        #expect(result.groups.count == 1)
        #expect(result.total == 3)
    }

    @Test("Grouping splits into sections whose counts sum to the total")
    func grouping() {
        var query = DeviceQuery()
        query.groupBy = .model
        let result = QueryEngine.run(query, on: index)
        #expect(result.isGrouped)
        #expect(result.groups.count == 2)
        #expect(result.groups.reduce(0) { $0 + $1.count } == result.total)
    }

    @Test("Capacity groups are ordered by size, not alphabetically")
    func groupOrdering() {
        var query = DeviceQuery()
        query.groupBy = .storage
        let titles = QueryEngine.run(query, on: index).groups.map(\.title)
        // Alphabetically "1 TB" < "256 GB" < "2 TB", which would be wrong.
        #expect(titles == ["256 GB", "1 TB", "2 TB"])
    }

    @Test("Health grouping separates blocked from merely flagged")
    func healthGrouping() {
        let index = InventoryIndex(devices: [
            makeDevice(imei: "351687741460108"),
            makeDevice(imei: "357431264701539", blacklist: .blacklisted),
            makeDevice(imei: "355190204867956", blacklist: .unknown),
        ])
        var query = DeviceQuery()
        query.groupBy = .health
        let titles = QueryEngine.run(query, on: index).groups.map(\.title)
        #expect(titles == ["Clean", "Needs Attention", "Blocked"])
    }

    @Test("Clearing filters keeps sort and grouping")
    func clearKeepsPresentation() {
        var query = DeviceQuery()
        query.sort = .imei
        query.groupBy = .status
        query.models = [.iPadProM5]
        query.clearFilters()
        #expect(!query.hasFilters)
        #expect(query.sort == .imei)
        #expect(query.groupBy == .status)
    }
}

// MARK: - Export

@Suite("Export")
struct ExportTests {

    private var index: InventoryIndex {
        InventoryIndex(devices: [
            makeDevice(imei: "351687741460108", remark: "plain"),
            makeDevice(imei: "357431264701539", remark: "shipped, then \"held\""),
        ])
    }

    @Test("CSV has a header and one line per record")
    func csvShape() {
        let csv = Exporter.csv(index.devices, index: index)
        let lines = csv.split(separator: "\r\n")
        #expect(lines.count == 3)
        #expect(lines[0].hasPrefix("IMEI,Model,Status"))
    }

    @Test("CSV quotes commas and doubles embedded quotes")
    func csvEscaping() {
        // Without this a note containing a comma shifts every later column.
        let csv = Exporter.csv(index.devices, index: index)
        #expect(csv.contains("\"shipped, then \"\"held\"\"\""))
    }

    @Test("JSON round-trips to valid parseable output")
    func jsonShape() throws {
        let data = try Exporter.json(index.devices, index: index)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        #expect(object?["recordCount"] as? Int == 2)
        let devices = object?["devices"] as? [[String: Any]]
        #expect(devices?.count == 2)
        #expect(devices?.first?["imeiValid"] as? Bool == true)
    }

    @Test("Filename carries format and scope")
    func filename() {
        let name = Exporter.filename(format: .csv, scope: .flagged)
        #expect(name.hasPrefix("device-records-flagged-"))
        #expect(name.hasSuffix(".csv"))
    }
}

// MARK: - Session

@Suite("Session storage")
struct SessionTests {

    @Test("A token near expiry counts as expired")
    func expiryMargin() {
        // 10s of life left: a request could outlive it in flight, so the client
        // must refresh rather than send a token about to be rejected.
        let nearly = StoredSession(
            accessToken: "a", refreshToken: "b",
            accessExpiresAt: Date().addingTimeInterval(10),
            username: "admin", role: .admin
        )
        #expect(nearly.isAccessExpired)

        let fresh = StoredSession(
            accessToken: "a", refreshToken: "b",
            accessExpiresAt: Date().addingTimeInterval(600),
            username: "admin", role: .admin
        )
        #expect(!fresh.isAccessExpired)
    }

    @Test("Keychain round-trip preserves the session")
    func keychain() {
        let session = StoredSession(
            accessToken: "access", refreshToken: "refresh",
            accessExpiresAt: Date().addingTimeInterval(1800),
            username: "tester", role: .user
        )
        TokenStore.save(session)
        defer { TokenStore.clear() }

        #expect(TokenStore.load()?.refreshToken == "refresh")
        #expect(TokenStore.load()?.role == .user)

        TokenStore.clear()
        #expect(TokenStore.load() == nil)
    }
}
