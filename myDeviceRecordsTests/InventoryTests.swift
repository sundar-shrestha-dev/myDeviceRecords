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
    make: DeviceMake? = nil,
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
    phone: String = "",
    iccid: String = "",
    assignedTo: String = "",
    primary: Bool = false,
    reward: RewardState = .free,
    claimedBy: String = "",
    claimReference: String = "",
    nonUS: Bool = false,
    daysAgo: Double = 0
) -> Device {
    Device(
        imei: imei, make: make ?? model.make, model: model, activation: activation,
        blacklist: blacklist, storage: storage, color: color, country: country,
        isUsed: used, lock: lock, status: status, carrier: carrier, remark: remark,
        dateAdded: Date(timeIntervalSince1970: 1_700_000_000 - daysAgo * 86_400),
        phoneNumber: phone, iccid: iccid, assignedTo: assignedTo, isPrimary: primary,
        rewardState: reward, claimedBy: claimedBy, claimReference: claimReference,
        isNonUS: nonUS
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

    @Test("A record cached by an older build still decodes")
    func decodesPreUpgradeCache() throws {
        // Exactly what 1.1 wrote to inventory.json: none of the line or reward
        // keys exist. The synthesized decoder rejects the whole file over a
        // single missing key, and Persistence swallows the error with `try?`,
        // so getting this wrong silently costs the user their offline cache on
        // upgrade rather than failing loudly.
        let json = """
        [{
          "model": "ipad_pro_m5", "activation": "active", "blacklist": "clean",
          "storage": "tb_2", "color": "space_black", "lock_state": "unlocked",
          "status": "installed", "country": "USA", "carrier": "", "remark": "",
          "is_used": false, "id": "7AE4F459-F3E7-4F12-A763-DA3A45F510C0",
          "imei": "351205742569858", "date_added": "2026-07-31T22:12:00Z"
        }]
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let devices = try decoder.decode([Device].self, from: json)

        #expect(devices.count == 1)
        let device = try #require(devices.first)
        // `make` was never written, so it falls back to the model's own maker.
        #expect(device.make == .apple)
        #expect(device.phoneNumber.isEmpty)
        #expect(device.rewardState == .free)
        #expect(device.availability == .free)
        #expect(!device.isNonUS)
        #expect(device.claimedAt == nil)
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

    @Test("Search finds a unit by its ICCID, however it was pasted")
    func iccidSearch() {
        let sims = InventoryIndex(devices: [
            makeDevice(imei: "351687741460108", iccid: "8901260000000000177"),
            makeDevice(imei: "357431264701539", iccid: "8901260000000000185"),
            makeDevice(imei: "355190204867956"),
        ])
        func found(_ text: String) -> [String] {
            var query = DeviceQuery()
            query.searchText = text
            return QueryEngine.run(query, on: sims).allDevices.map(\.imei).sorted()
        }

        #expect(found("8901260000000000177") == ["351687741460108"])
        // Blocks of four, as on the SIM carrier: one term, not five.
        #expect(found("8901 2600 0000 0000 185") == ["357431264701539"])
        #expect(found("8901-2600-0000-0000-177") == ["351687741460108"])
        #expect(found("iccid:8901 2600 0000 0000 177") == ["351687741460108"])
        // Part of one, dashed, as copied from a carrier bill.
        #expect(found("0000-0185") == ["357431264701539"])
        #expect(found("iccid:89012600") == ["351687741460108", "357431264701539"])
        #expect(found("sim:0177") == ["351687741460108"])
        #expect(found("8901 2600 0000 0000 999").isEmpty)
    }

    @Test("Search finds a unit by its phone number, however it was typed")
    func phoneSearch() {
        let lines = InventoryIndex(devices: [
            makeDevice(imei: "351687741460108", phone: "9725204786"),
            makeDevice(imei: "357431264701539", phone: "2146560281"),
            makeDevice(imei: "355190204867956", remark: "box 25"),
        ])
        func found(_ text: String) -> [String] {
            var query = DeviceQuery()
            query.searchText = text
            return QueryEngine.run(query, on: lines).allDevices.map(\.imei).sorted()
        }

        #expect(found("9725204786") == ["351687741460108"])
        #expect(found("(972) 520-4786") == ["351687741460108"])
        #expect(found("+1 972 520 4786") == ["351687741460108"])
        #expect(found("214.656.0281") == ["357431264701539"])
        #expect(found("phone:+1 (214) 656-0281") == ["357431264701539"])
        // Part of one, as copied with dots or brackets.
        #expect(found("972.520") == ["351687741460108"])
        #expect(found("(214)") == ["357431264701539"])
        #expect(found("469-555-0000").isEmpty)
    }

    @Test("Only a run of digits that adds up to a line or an ICCID is joined")
    func numberJoining() {
        #expect(SearchTerm.joiningNumbers(in: "8901 2600 0000 0000 177") == "8901260000000000177")
        #expect(SearchTerm.joiningNumbers(in: "moe 8901-2600-0000-0000-1770") == "moe 89012600000000001770")
        #expect(SearchTerm.joiningNumbers(in: "(972) 520-4786") == "9725204786")
        #expect(SearchTerm.joiningNumbers(in: "ks +1 972.520.4786") == "ks 9725204786")
        #expect(SearchTerm.joiningNumbers(in: "s25 256 2025") == "s25 256 2025")
        #expect(SearchTerm.joiningNumbers(in: "35 168774 146010 8") == "35 168774 146010 8")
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
        #expect(lines[0].hasPrefix("IMEI,IMEI 2,Serial,Make,Model,Status"))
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

// MARK: - Availability

@Suite("Availability")
struct AvailabilityTests {

    @Test("Derives the bucket from blacklist, market, and reward state")
    func buckets() {
        #expect(makeDevice().availability == .free)
        #expect(makeDevice(reward: .reserved).availability == .reserved)
        #expect(makeDevice(reward: .claimed).availability == .claimed)
        #expect(makeDevice(blacklist: .blacklisted).availability == .blacklisted)
        #expect(makeDevice(nonUS: true).availability == .nonUS)
    }

    @Test("Ineligibility wins over reward state")
    func ineligibilityWins() {
        // A unit blacklisted *after* its reward was claimed must never read as
        // claimable again — and its reward history has to survive underneath,
        // or the claim stops being auditable.
        let blacklisted = makeDevice(blacklist: .blacklisted, reward: .claimed, claimedBy: "R")
        #expect(blacklisted.availability == .blacklisted)
        #expect(blacklisted.rewardState == .claimed)
        #expect(blacklisted.claimedBy == "R")

        // Blacklist is checked before market, so a unit that is both reads as
        // blacklisted — the more serious of the two.
        let both = makeDevice(blacklist: .blacklisted, nonUS: true)
        #expect(both.availability == .blacklisted)
    }

    @Test("Only free counts as available")
    func onlyFreeIsAvailable() {
        #expect(makeDevice().isAvailable)
        #expect(!makeDevice(reward: .reserved).isAvailable)
        #expect(Availability.blacklisted.isIneligible)
        #expect(Availability.nonUS.isIneligible)
        #expect(!Availability.reserved.isIneligible)
    }

    @Test("Index tallies every bucket, including empty ones")
    func tally() {
        let index = InventoryIndex(devices: [
            makeDevice(imei: "351687741460108"),
            makeDevice(imei: "357431264701539", reward: .claimed, claimedBy: "R"),
            makeDevice(imei: "355190204867956", blacklist: .blacklisted),
        ])
        #expect(index.freeCount == 1)
        #expect(index.rewardClaimedCount == 1)
        #expect(index.reservedCount == 0)
        #expect(index.ineligibleCount == 1)
    }
}

// MARK: - Claim groups

@Suite("Claim groups")
struct ClaimGroupTests {

    private func claim(_ imei: String, holder: String, reference: String,
                       state: RewardState = .claimed,
                       blacklist: BlacklistState = .clean) -> Device {
        makeDevice(imei: imei, blacklist: blacklist, reward: state,
                   claimedBy: holder, claimReference: reference)
    }

    @Test("Free units belong to no group")
    func freeExcluded() {
        let groups = ClaimGroup.build(from: [makeDevice(), makeDevice(imei: "2")])
        #expect(groups.isEmpty)
    }

    @Test("A person's two claims stay apart via the reference")
    func referenceIsPartOfIdentity() {
        let groups = ClaimGroup.build(from: [
            claim("1", holder: "R", reference: "TM-1"),
            claim("2", holder: "R", reference: "TM-2"),
        ])
        #expect(groups.count == 2)
    }

    @Test("A complete group of four reports no note")
    func completeGroup() {
        let groups = ClaimGroup.build(from: (1...4).map {
            claim("\($0)", holder: "R", reference: "TM-1")
        })
        #expect(groups.count == 1)
        #expect(groups[0].size == 4)
        #expect(groups[0].isComplete)
        #expect(groups[0].note.isEmpty)
        #expect(!groups[0].needsAttention)
    }

    @Test("Short and oversized groups are both reported")
    func wrongSize() {
        let short = ClaimGroup.build(from: (1...3).map {
            claim("\($0)", holder: "R", reference: "TM-1")
        })
        #expect(short[0].note == "Needs 1 more to reach 4")

        let over = ClaimGroup.build(from: (1...5).map {
            claim("\($0)", holder: "R", reference: "TM-1")
        })
        #expect(over[0].note.contains("5 units"))
    }

    @Test("A unit that went blacklisted after the fact blocks its group")
    func blockedBeatsSize() {
        // The group still looks like four, but it isn't — and that has to
        // outrank the size note, which would otherwise say nothing at all.
        var devices = (1...3).map { claim("\($0)", holder: "R", reference: "TM-1") }
        devices.append(claim("4", holder: "R", reference: "TM-1", blacklist: .blacklisted))

        let groups = ClaimGroup.build(from: devices)
        #expect(groups[0].size == 4)
        #expect(groups[0].isComplete)
        #expect(groups[0].blocked.count == 1)
        #expect(groups[0].note == "1 unit in this claim can no longer be used")
    }

    @Test("Reserved-but-unattributed units get their own group")
    func unattributed() {
        let groups = ClaimGroup.build(from: [
            makeDevice(imei: "1", reward: .reserved)
        ])
        #expect(groups.count == 1)
        #expect(groups[0].claimedBy == "Unattributed")
    }

    @Test("A group is claimed only when every unit in it is")
    func groupState() {
        let mixed = ClaimGroup.build(from: [
            claim("1", holder: "R", reference: "TM-1", state: .claimed),
            claim("2", holder: "R", reference: "TM-1", state: .reserved),
        ])
        #expect(mixed[0].state == .reserved)
    }

    @Test("Groups needing attention sort first")
    func ordering() {
        var devices = (1...4).map { claim("a\($0)", holder: "A", reference: "TM-1") }
        devices += (1...3).map { claim("z\($0)", holder: "Z", reference: "TM-2") }

        let groups = ClaimGroup.build(from: devices)
        #expect(groups.first?.claimedBy == "Z")
    }
}

// MARK: - Line assignment

@Suite("Line assignment")
struct LineTests {

    @Test("Numbers normalize to bare digits so duplicates compare equal")
    func normalization() {
        #expect(Phone.normalize("+1 (214) 656-0281") == "2146560281")
        #expect(Phone.normalize("214-656-0281") == "2146560281")
        #expect(Phone.normalize("12146560281") == "2146560281")
        // An 11-digit number not starting with 1 is not a US country code.
        #expect(Phone.normalize("22146560281") == "22146560281")
    }

    @Test("Formats a 10-digit US number, leaves anything else alone")
    func formatting() {
        #expect(Phone.formatDisplay("2146560281") == "214-656-0281")
        #expect(Phone.formatDisplay("12146560281") == "214-656-0281")
        #expect(Phone.formatDisplay("12345") == "12345")
    }

    @Test("A line on two units is flagged on both")
    func duplicateLines() {
        let index = InventoryIndex(devices: [
            makeDevice(imei: "351687741460108", phone: "2146560281"),
            makeDevice(imei: "357431264701539", phone: "2146560281"),
            makeDevice(imei: "355190204867956", phone: "9725204786"),
        ])
        #expect(index.duplicatePhoneNumbers == ["2146560281"])
        #expect(index.issueCounts[.duplicatePhoneNumber] == 2)
        #expect(index.duplicateNumberGroups.count == 1)
        #expect(index.duplicateNumberGroups[0].value == "214-656-0281")
    }

    @Test("Blank numbers are not a collision")
    func blankIsNotDuplicate() {
        // Most of the Apple sheet has no line at all; treating that as a
        // collision would flag the entire inventory.
        let index = InventoryIndex(devices: [
            makeDevice(imei: "351687741460108"),
            makeDevice(imei: "357431264701539"),
        ])
        #expect(index.duplicatePhoneNumbers.isEmpty)
        #expect(index.issueCounts[.duplicatePhoneNumber] == nil)
    }

    @Test("A live line with no SIM on file is flagged")
    func missingSIM() {
        let index = InventoryIndex(devices: [
            // In service on a line, no ICCID — cannot be reconciled to a bill.
            makeDevice(imei: "351687741460108", status: .installed, phone: "2146560281"),
            // In service with a SIM recorded — fine.
            makeDevice(imei: "357431264701539", status: .installed,
                       phone: "9725204786", iccid: "8901260123456789012"),
            // Not in service, so no SIM is expected.
            makeDevice(imei: "355190204867956", status: .notInstalled, phone: "3099433200"),
        ])
        #expect(index.issueCounts[.missingSIM] == 1)
    }

    @Test("Previously-claimed is its own verdict, not blacklisted")
    func previouslyClaimed() {
        let device = makeDevice(blacklist: .previouslyClaimed)
        let index = InventoryIndex(devices: [device])
        #expect(index.issues(for: device).contains(.previouslyClaimed))
        // Not blacklisted today, so it stays claimable.
        #expect(device.availability == .free)
    }
}

// MARK: - Non-Apple stock

@Suite("Non-Apple stock")
struct NonAppleTests {

    @Test("Parses non-Apple models ahead of the loose Apple matches")
    func modelParsing() {
        // "air" and "pro" occur in other makers' names, so the non-Apple
        // branches have to run first.
        #expect(DeviceModel.parse("Galaxy S25 Ultra") == .galaxyS25Ultra)
        #expect(DeviceModel.parse("Galaxy S25+") == .galaxyS25Plus)
        #expect(DeviceModel.parse("Galaxy S25") == .galaxyS25)
        #expect(DeviceModel.parse("Z Fold 6") == .galaxyZFold)
        #expect(DeviceModel.parse("Pixel 10 Pro") == .pixel10Pro)
        #expect(DeviceModel.parse("Pixel 10") == .pixel10)
    }

    @Test("Make parses from free text and follows the model by default")
    func makeParsing() {
        #expect(DeviceMake.parse("Samsung") == .samsung)
        #expect(DeviceMake.parse("galaxy") == .samsung)
        #expect(DeviceMake.parse("Pixel") == .google)
        #expect(DeviceMake.parse("moto") == .motorola)
        #expect(DeviceMake.parse("") == .other)
        #expect(DeviceModel.galaxyZFlip.make == .samsung)
        #expect(DeviceModel.iPadProM5.make == .apple)
        #expect(DeviceModel.other.make == .other)
    }

    @Test("Unknown capacity and finish are representable rather than guessed")
    func unknownIsNotAGuess() {
        // Half the non-Apple sheet leaves these blank; defaulting to 256 GB or
        // a colour would invent inventory that isn't there.
        #expect(StorageTier.parse("") == .unknown)
        #expect(StorageTier.parse("128GB") == .gb128)
        #expect(DeviceColor.parse("") == .unknown)
        #expect(DeviceColor.parse("Titanium") == .titanium)
        #expect(StorageTier.unknown.gigabytes == 0)
    }

    @Test("An unrecognized wire value falls back instead of failing the decode")
    func toleratesUnknownWireValues() throws {
        // One unknown string must not take down the whole page of results.
        let json = """
        {
          "make": "nothing-like-this", "model": "future_phone_99",
          "activation": "active", "blacklist": "clean", "storage": "pb_1",
          "color": "chartreuse", "lock_state": "unlocked", "status": "installed",
          "country": "USA", "carrier": "", "remark": "", "is_used": false,
          "id": "7AE4F459-F3E7-4F12-A763-DA3A45F510C0",
          "imei": "351205742569858",
          "date_added": "2026-07-31T22:12:00Z"
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let device = try decoder.decode(Device.self, from: json)
        #expect(device.make == .other)
        #expect(device.model == .other)
        #expect(device.storage == .unknown)
        #expect(device.color == .unknown)
        // The values it did understand still land correctly.
        #expect(device.status == .installed)
    }

    @Test("New fields survive a decode and a write payload round-trip")
    func newFieldsOnTheWire() throws {
        let json = """
        {
          "make": "samsung", "model": "galaxy_s25_ultra", "activation": "active",
          "blacklist": "clean", "storage": "gb_512", "color": "unknown",
          "lock_state": "unlocked", "status": "installed", "country": "USA",
          "carrier": "T-Mobile", "remark": "", "is_used": false,
          "id": "7AE4F459-F3E7-4F12-A763-DA3A45F510C0",
          "imei": "351205742569858", "imei2": "351205742569866",
          "serial_number": "R5CY54T6VRK",
          "phone_number": "2146560281", "iccid": "8901260123456789012",
          "assigned_to": "R. Adhikari", "is_primary": true,
          "reward_state": "claimed", "claimed_by": "R. Adhikari",
          "claim_reference": "TM-4417", "is_non_us": false,
          "date_added": "2026-07-31T22:12:00Z"
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let device = try decoder.decode(Device.self, from: json)

        #expect(device.make == .samsung)
        #expect(device.phoneNumber == "2146560281")
        #expect(device.formattedPhoneNumber == "214-656-0281")
        #expect(device.assignedTo == "R. Adhikari")
        #expect(device.isPrimary)
        #expect(device.rewardState == .claimed)
        #expect(device.availability == .claimed)
        #expect(device.serialNumber == "R5CY54T6VRK")

        let payload = device.writePayload
        #expect(payload["make"] as? String == "samsung")
        #expect(payload["phone_number"] as? String == "2146560281")
        #expect(payload["assigned_to"] as? String == "R. Adhikari")
        #expect(payload["reward_state"] as? String == "claimed")
        #expect(payload["is_primary"] as? Bool == true)
        // Absent optional timestamps are omitted, not sent as null — the PATCH
        // body drops nulls server-side, so a null would be a confusing no-op.
        #expect(payload["claimed_at"] == nil)
    }

    @Test("Reads the non-Apple sheet layout")
    func nonAppleCSV() {
        let csv = """
        IMEI,Make,Model,Number,ICCID,User,Primary,Used,Non US\r
        351687741460108,Samsung,Galaxy S25 Ultra,214-656-0281,8901260123456789012,R. Adhikari,*,Yes,No\r
        357431264701539,Google,Pixel 10,,,S. Thapa,,No,Yes\r
        """
        let devices = CSVReader.devices(from: csv)
        #expect(devices.count == 2)

        #expect(devices[0].make == .samsung)
        #expect(devices[0].model == .galaxyS25Ultra)
        #expect(devices[0].phoneNumber == "2146560281")
        #expect(devices[0].isPrimary)
        // A holder plus a "Used" mark is how the sheet records a spent claim.
        #expect(devices[0].rewardState == .claimed)
        #expect(devices[0].claimedBy == "R. Adhikari")

        #expect(devices[1].make == .google)
        #expect(devices[1].isNonUS)
        #expect(!devices[1].isPrimary)
        #expect(devices[1].rewardState == .free)
        // Unclaimed units carry no attribution, so they can't drift into
        // somebody's claim group.
        #expect(devices[1].claimedBy.isEmpty)
    }
}

// MARK: - New query facets

@Suite("Reward and line filters")
struct RewardFilterTests {

    private var index: InventoryIndex {
        InventoryIndex(devices: [
            makeDevice(imei: "351687741460108", model: .galaxyS25Ultra,
                       phone: "2146560281", iccid: "8901260123456789012",
                       assignedTo: "R. Adhikari", primary: true,
                       reward: .claimed, claimedBy: "R. Adhikari", claimReference: "TM-1"),
            makeDevice(imei: "357431264701539", model: .pixel10,
                       phone: "9725204786", assignedTo: "S. Thapa", reward: .reserved,
                       claimedBy: "S. Thapa", claimReference: "TM-2"),
            makeDevice(imei: "355190204867956", model: .iPhone17ProMax, nonUS: true),
            makeDevice(imei: "353621718999143", model: .iPhone17ProMax),
        ])
    }

    @Test("Availability facet selects the derived bucket")
    func availabilityFacet() {
        var query = DeviceQuery()
        query.availabilities = [.free]
        #expect(QueryEngine.run(query, on: index).total == 1)

        query.availabilities = [.claimed, .reserved]
        #expect(QueryEngine.run(query, on: index).total == 2)

        query.availabilities = [.nonUS]
        #expect(QueryEngine.run(query, on: index).total == 1)
    }

    @Test("Make facet separates Apple from the rest")
    func makeFacet() {
        var query = DeviceQuery()
        query.makes = [.apple]
        #expect(QueryEngine.run(query, on: index).total == 2)
        query.makes = [.samsung, .google]
        #expect(QueryEngine.run(query, on: index).total == 2)
    }

    @Test("Line and SIM presence filter independently")
    func presenceFilters() {
        var query = DeviceQuery()
        query.line = .present
        #expect(QueryEngine.run(query, on: index).total == 2)
        query.line = .absent
        #expect(QueryEngine.run(query, on: index).total == 2)

        query = DeviceQuery()
        query.sim = .present
        #expect(QueryEngine.run(query, on: index).total == 1)
    }

    @Test("Market filter uses the flag, not the country text")
    func marketFilter() {
        var query = DeviceQuery()
        query.market = .nonUS
        #expect(QueryEngine.run(query, on: index).total == 1)
        query.market = .us
        #expect(QueryEngine.run(query, on: index).total == 3)
    }

    @Test("Primary-only narrows to the marked line")
    func primaryOnly() {
        var query = DeviceQuery()
        query.onlyPrimary = true
        #expect(QueryEngine.run(query, on: index).total == 1)
    }

    @Test("Assignee facet matches the holder exactly")
    func assigneeFacet() {
        var query = DeviceQuery()
        query.assignees = ["R. Adhikari"]
        #expect(QueryEngine.run(query, on: index).total == 1)
        #expect(index.assignees == ["R. Adhikari", "S. Thapa"])
    }

    @Test("Scoped search reaches the new fields")
    func scopedSearch() {
        var query = DeviceQuery()
        // Separators the user types are stripped before comparing, so the
        // stored digits still match.
        query.searchText = "phone:214-656"
        #expect(QueryEngine.run(query, on: index).total == 1)

        query.searchText = "assigned:thapa"
        #expect(QueryEngine.run(query, on: index).total == 1)

        query.searchText = "claim:tm-1"
        #expect(QueryEngine.run(query, on: index).total == 1)

        query.searchText = "make:samsung"
        #expect(QueryEngine.run(query, on: index).total == 1)
    }

    @Test("Grouping by claim keeps unclaimed units in their own section, last")
    func claimGrouping() {
        var query = DeviceQuery()
        query.groupBy = .claim
        let groups = QueryEngine.run(query, on: index).groups
        #expect(groups.count == 3)
        #expect(groups.last?.title == "No Claim")
        #expect(groups.last?.count == 2)
    }

    @Test("Grouping by holder pins Unassigned to the bottom")
    func assigneeGrouping() {
        var query = DeviceQuery()
        query.groupBy = .assignee
        let titles = QueryEngine.run(query, on: index).groups.map(\.title)
        #expect(titles.last == "Unassigned")
    }

    @Test("Availability sort runs free through ineligible")
    func availabilitySort() {
        var query = DeviceQuery()
        query.sort = .availability
        query.sortAscending = true
        let first = QueryEngine.run(query, on: index).allDevices.first
        #expect(first?.availability == .free)
    }

    @Test("Unassigned sorts last, not first")
    func assigneeSort() {
        var query = DeviceQuery()
        query.sort = .assignee
        query.sortAscending = true
        #expect(QueryEngine.run(query, on: index).allDevices.first?.assignedTo == "R. Adhikari")
    }

    @Test("New facets count toward the filter badge")
    func filterCount() {
        var query = DeviceQuery()
        query.availabilities = [.free]
        query.makes = [.samsung]
        query.line = .present
        query.market = .us
        query.onlyPrimary = true
        #expect(query.activeFilterCount == 5)

        query.clearFilters()
        #expect(!query.hasFilters)
        #expect(query.line == .any)
        #expect(query.market == .any)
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

// MARK: - Barcode scanning

@Suite("Barcode scanning")
struct ScanFieldTests {

    // 351687741460108 is the valid IMEI used throughout these tests.
    private static let imei = "351687741460108"

    @Test("Reads a bare IMEI barcode")
    func plainIMEI() {
        #expect(ScanField.imei.value(in: Self.imei) == Self.imei)
        #expect(ScanField.imei2.value(in: Self.imei) == Self.imei)
    }

    @Test("Digs the IMEI out of a labelled or punctuated payload")
    func wrappedIMEI() {
        #expect(ScanField.imei.value(in: "IMEI: \(Self.imei)") == Self.imei)
        #expect(ScanField.imei.value(in: "35 168774 146010 8") == Self.imei)
        #expect(ScanField.imei.value(in: "\u{1D}01\(Self.imei)") == Self.imei)
    }

    @Test("Completes a 14-digit body with its check digit")
    func bodyOnly() {
        #expect(ScanField.imei.value(in: String(Self.imei.dropLast())) == Self.imei)
    }

    /// The point of the whole exercise: the other codes on the same label must
    /// not land in the IMEI field.
    @Test("Refuses codes that aren't an IMEI")
    func rejectsOtherCodes() {
        #expect(ScanField.imei.value(in: "R5CY54T6VRK") == nil)          // serial
        #expect(ScanField.imei.value(in: "MG8H4LL/A") == nil)            // part number
        #expect(ScanField.imei.value(in: "889912345678") == nil)         // 12-digit SKU
        // Right length, wrong number — one digit off the real IMEI.
        #expect(ScanField.imei.value(in: "351687741460107") == nil)
    }

    @Test("Reads a 20-digit ICCID and prefers the checksummed length")
    func iccidTwenty() {
        // 8901260228767862744 is 19 digits; 3 completes the Luhn check.
        let iccid = "89012602287678627443"
        #expect(ScanField.iccid.value(in: iccid) == iccid)
        #expect(ScanField.iccid.value(in: "ICCID \(iccid)") == iccid)
        #expect(Luhn.isValid(iccid))
    }

    @Test("Falls back to 19 digits when there is no checksummed twenty")
    func iccidNineteen() {
        let iccid = "8901260228767862744"
        #expect(ScanField.iccid.value(in: iccid) == iccid)
    }

    @Test("Refuses codes that aren't an ICCID")
    func rejectsNonICCID() {
        #expect(ScanField.iccid.value(in: Self.imei) == nil)             // the IMEI beside it
        #expect(ScanField.iccid.value(in: "1234567890123456789") == nil) // 19 digits, no 89
    }

    @Test("Luhn completes a body it can check")
    func checkDigit() {
        #expect(Luhn.checkDigit(for: "35168774146010") == "8")
        #expect(Luhn.isValid("35168774146010" + "8"))
        #expect(Luhn.checkDigit(for: "") == nil)
        #expect(Luhn.checkDigit(for: "abc") == nil)
    }
}

// MARK: - T-Mobile BYOD

@Suite("BYOD check")
struct BYODTests {

    /// The exact payload T-Mobile returned for a Galaxy S25 Ultra.
    private static let payload: [String: Any] = [
        "imei": "358574633504149",
        "blockStatus": ["blockStatus": "UNBLOCKED"],
        "lockStatus": ["lockStatus": "LOCKED"],
        "networkCompatibility": [
            "compatibility": "Fully Compatible",
            "deviceManufacturer": "Samsung",
            "deviceMarketingName": "Galaxy S25 Ultra",
        ],
        "serviceUp": true,
        "simType": "PESIM",
        "esimSupported": "Y",
        "satelliteCompatible": true,
        "deviceType": "CELLPHONES",
        "deviceColor": "Titanium Silverblue",
        "deviceMemory": "256",
        "validEid": true,
    ]

    private static var check: BYODCheck { BYODCheck(carrier: .tmobile, payload: payload) }

    @Test("Unwraps the self-named nesting and the mixed boolean spellings")
    func decoding() {
        let check = Self.check
        #expect(check.imei == "358574633504149")
        #expect(check.compatibility == "Fully Compatible")
        #expect(check.manufacturer == "Samsung")
        #expect(check.marketingName == "Galaxy S25 Ultra")
        // {"lockStatus": {"lockStatus": "LOCKED"}}
        #expect(check.lockStatus == "LOCKED")
        #expect(check.blockStatus == "UNBLOCKED")
        // "Y" and true both mean yes.
        #expect(check.esimSupported == true)
        #expect(check.satelliteCompatible == true)
        #expect(check.deviceMemory == "256")
    }

    @Test("Reads the verdict")
    func verdict() {
        let check = Self.check
        #expect(check.isCompatible == true)
        #expect(check.isBlocked == false)
        #expect(check.lock == .locked)
        #expect(check.blacklist == .clean)
        #expect(check.make == .samsung)
        #expect(check.model == .galaxyS25Ultra)
        #expect(check.storage == .gb256)
    }

    @Test("An empty payload asserts nothing")
    func emptyPayload() {
        let blank = BYODCheck(carrier: .tmobile, payload: [:])
        #expect(blank.isCompatible == nil)
        #expect(blank.isBlocked == nil)
        #expect(blank.lock == nil)
        #expect(blank.blacklist == nil)
        #expect(blank.model == nil)
        #expect(blank.storage == nil)
        #expect(blank.proposals(for: makeDevice()).isEmpty)
    }

    @Test("Proposes the fields T-Mobile is authoritative on")
    func proposesLockAndBlock() {
        // Record says unlocked and unverified; T-Mobile says locked and clean.
        let device = makeDevice(blacklist: .unknown, lock: .unlocked)
        let proposals = Self.check.proposals(for: device)
        let labels = proposals.map(\.label)

        #expect(labels.contains("SIM lock"))
        #expect(labels.contains("Blacklist"))

        let updated = device.applying(proposals)
        #expect(updated.lock == .locked)
        #expect(updated.blacklist == .clean)
    }

    /// The whole point of the diff: a record that already agrees is left alone.
    @Test("Proposes nothing when the record already agrees")
    func agreementProposesNothing() {
        let device = makeDevice(
            make: .samsung, model: .galaxyS25Ultra, storage: .gb256,
            blacklist: .clean, lock: .locked
        )
        #expect(Self.check.proposals(for: device).isEmpty)
    }

    /// T-Mobile's device database is not the authority on what is in the box,
    /// so a model already recorded by hand is never overwritten.
    @Test("Never overwrites an identity the record already states")
    func identityIsNotOverwritten() {
        let device = makeDevice(
            make: .samsung, model: .galaxyS25Plus, storage: .gb512,
            blacklist: .clean, lock: .locked
        )
        #expect(Self.check.proposals(for: device).isEmpty)

        // But it does fill in what the record left blank.
        let vague = makeDevice(
            make: .other, model: .other, storage: .unknown,
            blacklist: .clean, lock: .locked
        )
        let filled = vague.applying(Self.check.proposals(for: vague))
        #expect(filled.make == .samsung)
        #expect(filled.model == .galaxyS25Ultra)
        #expect(filled.storage == .gb256)
    }

    /// Their finish vocabulary isn't ours, and a guessed finish counts as a
    /// recorded one.
    @Test("Never proposes a finish")
    func finishIsNeverProposed() {
        let device = makeDevice(make: .other, model: .other, color: .unknown)
        #expect(!Self.check.proposals(for: device).map(\.label).contains("Finish"))
    }

    @Test("A blocked IMEI reads as blacklisted")
    func blockedIsBlacklisted() {
        var payload = Self.payload
        payload["blockStatus"] = ["blockStatus": "BLOCKED"]
        let check = BYODCheck(carrier: .tmobile, payload: payload)
        #expect(check.isBlocked == true)
        #expect(check.blacklist == .blacklisted)
    }
}

// MARK: - Keeping a carrier check

@Suite("Carrier check persistence")
struct BYODPersistenceTests {

    private static let check = BYODCheck(carrier: .tmobile, payload: [
        "blockStatus": ["blockStatus": "UNBLOCKED"],
        "lockStatus": ["lockStatus": "LOCKED"],
        "networkCompatibility": [
            "compatibility": "Fully Compatible",
            "deviceManufacturer": "Samsung",
            "deviceMarketingName": "Galaxy S25 Ultra",
        ],
    ])

    @Test("Recording a check stamps the verdict and the date under its carrier")
    func recordsVerdict() {
        let when = Date(timeIntervalSince1970: 1_780_000_000)
        let device = makeDevice().recording(Self.check, at: when)
        let record = device.check(from: .tmobile)

        #expect(record?.checkedAt == when)
        #expect(record?.verdict == "Fully Compatible")
        #expect(record?.blockStatus == "UNBLOCKED")
        #expect(record?.lockStatus == "LOCKED")
        #expect(record?.deviceName == "Samsung Galaxy S25 Ultra")
        // Nothing was written for a carrier that wasn't asked.
        #expect(device.check(from: .att) == nil)
    }

    /// The whole reason the verdicts are a map: a unit can be fine on one
    /// network and blocked on another, and checking one must not erase the
    /// other's answer.
    @Test("One carrier's answer never overwrites another's")
    func carriersAreIndependent() {
        let att = BYODCheck(carrier: .att, payload: [
            "content": ["deviceDetails": ["deviceFriendlyName": "Samsung Galaxy S26 Ultra - 256GB - Black", "make": "SAMSNG"]],
        ])

        let device = makeDevice()
            .recording(Self.check)
            .recording(att)

        #expect(device.check(from: .tmobile)?.verdict == "Fully Compatible")
        #expect(device.check(from: .att)?.verdict == "Compatible")
        #expect(device.checkedCarriers == [.tmobile, .att])
    }

    /// "We checked and it agreed" is a fact worth keeping — without it the same
    /// unit gets re-checked forever.
    @Test("A check that changes nothing is still recorded")
    func recordsEvenWhenNothingChanges() {
        let device = makeDevice(
            make: .samsung, model: .galaxyS25Ultra, storage: .gb256,
            blacklist: .clean, lock: .locked
        )
        #expect(Self.check.proposals(for: device).isEmpty)

        let recorded = device.recording(Self.check)
        #expect(recorded.check(from: .tmobile)?.checkedAt != nil)
        #expect(recorded.check(from: .tmobile)?.verdict == "Fully Compatible")
    }

    @Test("Recording carries accepted proposals through with it")
    func recordsWithProposals() {
        let device = makeDevice(blacklist: .unknown, lock: .unlocked)
        let recorded = device.recording(Self.check, proposals: Self.check.proposals(for: device))

        #expect(recorded.lock == .locked)
        #expect(recorded.blacklist == .clean)
        #expect(recorded.check(from: .tmobile)?.checkedAt != nil)
    }

    /// The verdict is a carrier's report on a day, not something the inventory
    /// asserts — the two must not be collapsed into one field.
    @Test("The stored verdict stays separate from lock and blacklist")
    func verdictIsNotTheRecord() {
        // Accept the check, then correct the record by hand afterwards.
        var device = makeDevice(lock: .unlocked).recording(Self.check, proposals: [])
        device.lock = .unlocked

        // The record says unlocked; the stored verdict still says T-Mobile
        // reported LOCKED, and both facts survive.
        #expect(device.lock == .unlocked)
        #expect(device.check(from: .tmobile)?.lockStatus == "LOCKED")
    }

    @Test("The verdict round-trips through the wire format")
    func wireFormat() throws {
        let when = Date(timeIntervalSince1970: 1_780_000_000)
        let payload = makeDevice().recording(Self.check, at: when).writePayload
        let checks = try #require(payload["byod_checks"] as? [String: [String: Any]])
        let tmobile = try #require(checks["tmobile"])

        #expect(tmobile["verdict"] as? String == "Fully Compatible")
        #expect(tmobile["block_status"] as? String == "UNBLOCKED")
        #expect(tmobile["lock_status"] as? String == "LOCKED")
        #expect(tmobile["device_name"] as? String == "Samsung Galaxy S25 Ultra")
        #expect(tmobile["checked_at"] != nil)
    }

    /// A record cached or served before these columns existed must still load.
    @Test("A payload with no check decodes to an unchecked record")
    func decodesWithoutCheck() throws {
        let json = """
        {
          "model": "galaxy_s25_ultra", "activation": "active", "blacklist": "clean",
          "storage": "gb_256", "color": "unknown", "lock_state": "unlocked",
          "status": "not_installed", "country": "USA", "carrier": "", "remark": "",
          "is_used": false, "id": "7AE4F459-F3E7-4F12-A763-DA3A45F510C0",
          "imei": "351205742569858", "date_added": "2026-07-31T22:12:00Z"
        }
        """.data(using: .utf8)!

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let device = try decoder.decode(Device.self, from: json)

        #expect(device.byodChecks.isEmpty)
        #expect(device.check(from: .tmobile) == nil)
    }
}

// MARK: - The other two carriers

@Suite("AT&T and Verizon")
struct OtherCarrierTests {

    /// AT&T states the handset only in `deviceFriendlyName`; their `make` is a
    /// stock code and `model` a hardware SKU.
    @Test("Reads AT&T's friendly name into make, model, capacity and colour")
    func attIdentification() {
        let check = BYODCheck(carrier: .att, payload: [
            "content": [
                "simDetails": [["simType": "esim", "default": false]],
                "deviceDetails": [
                    "imei": "350687015256480",
                    "make": "SAMSNG",
                    "model": "SM-S948U1",
                    "eid": "KNiuBwBO",
                    "deviceCategoryType": "Phone",
                    "deviceFriendlyName": "Samsung Galaxy S26 Ultra - 256GB - Black",
                ],
            ],
        ])

        #expect(check.compatibility == "Compatible")
        #expect(check.manufacturer == "Samsung")
        #expect(check.marketingName == "Galaxy S26 Ultra")
        #expect(check.deviceMemory == "256")
        #expect(check.deviceColor == "Black")
        #expect(check.esimSupported == true)
        // The name parses cleanly enough to match our own model list.
        #expect(check.model == .galaxyS26Ultra)
        #expect(check.storage == .gb256)
    }

    /// A handset AT&T won't take comes back with no deviceDetails at all.
    @Test("An unidentified handset reads as not compatible")
    func attRejection() {
        let check = BYODCheck(carrier: .att, payload: ["content": [:]])
        #expect(check.compatibility == "Not compatible")
        #expect(check.isCompatible == false)
    }

    @Test("Reads Verizon's device info")
    func verizonIdentification() {
        let check = BYODCheck(carrier: .verizon, payload: [
            "serviceHeader": ["statusMsg": "SUCCESS", "statusCode": "00"],
            "serviceBody": ["serviceResponse": ["context": ["deviceInfo": [
                "deviceESimCompatible": "true",
                "deviceDisplayName": "SAM GS25 ULTRA US",
                "make": "Samsung",
                "imei1": "358574633980711",
                "smartPhone": true,
                "devicePlanCompatible": true,
            ]]]],
        ])

        #expect(check.compatibility == "Compatible")
        #expect(check.manufacturer == "Samsung")
        #expect(check.esimSupported == true)
        #expect(check.deviceType == "Phone")
        // Their display name is internal shorthand, not a marketing name, so
        // it must not be mistaken for one of our models.
        #expect(check.marketingName == "SAM GS25 ULTRA US")
        #expect(check.model == nil)
    }

    /// Neither reports block or lock status, so neither may ever propose a
    /// change to the two fields T-Mobile is authoritative on.
    @Test("Neither proposes a blacklist or lock change")
    func noBlockOrLockProposals() {
        let device = makeDevice(make: .other, model: .other, blacklist: .unknown, lock: .unlocked)

        for check in [
            BYODCheck(carrier: .att, payload: ["content": ["deviceDetails": [
                "make": "SAMSNG", "deviceFriendlyName": "Samsung Galaxy S26 Ultra - 256GB - Black",
            ]]]),
            BYODCheck(carrier: .verizon, payload: [
                "serviceHeader": ["statusCode": "00"],
                "serviceBody": ["serviceResponse": ["context": ["deviceInfo": [
                    "make": "Samsung", "devicePlanCompatible": true,
                ]]]],
            ]),
        ] {
            let labels = check.proposals(for: device).map(\.label)
            #expect(!labels.contains("Blacklist"))
            #expect(!labels.contains("SIM lock"))
        }
    }
}

// MARK: - Incremental sync

@Suite("Incremental sync")
struct SyncMergeTests {

    @Test("A delta replaces changed rows, adds new ones, and drops trashed ones")
    func mergeAppliesEveryKindOfChange() {
        let kept = makeDevice(imei: "351687741460108")
        var edited = makeDevice(imei: "356938035643809", status: .notInstalled)
        var doomed = makeDevice(imei: "490154203237518")
        let current = [kept, edited, doomed]

        edited.status = .installed
        doomed.deletedAt = Date()
        let added = makeDevice(imei: "352099001761481", daysAgo: -1)

        let merged = InventoryStore.merge(current, applying: [edited, doomed, added])

        #expect(merged.map(\.imei) == [added.imei, kept.imei, edited.imei])
        #expect(merged.first { $0.id == edited.id }?.status == .installed)
        #expect(!merged.contains { $0.id == doomed.id })
    }

    @Test("An empty delta leaves the cache untouched")
    func emptyDeltaIsNoOp() {
        let current = [makeDevice(imei: "351687741460108"), makeDevice(imei: "356938035643809")]
        #expect(InventoryStore.merge(current, applying: []) == current)
    }

    @Test("A trashed row that was never cached is simply ignored")
    func unknownDeletionIsIgnored() {
        let current = [makeDevice(imei: "351687741460108")]
        var ghost = makeDevice(imei: "356938035643809")
        ghost.deletedAt = Date()
        #expect(InventoryStore.merge(current, applying: [ghost]) == current)
    }

    @Test("deleted_at round-trips through the wire format")
    func deletedAtDecodes() throws {
        let json = """
        {"id":"7B1F8C2E-5D3A-4F6B-9C8D-1E2F3A4B5C6D","imei":"351687741460108",
         "model":"iphone_17_pro_max","activation":"active","blacklist":"clean",
         "storage":"gb_256","color":"blue","country":"USA","is_used":false,
         "lock_state":"unlocked","status":"not_installed","carrier":"","remark":"",
         "date_added":"2026-08-01T12:00:00Z","deleted_at":"2026-09-01T09:30:00Z","deleted_by":"admin"}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let device = try decoder.decode(Device.self, from: Data(json.utf8))
        #expect(device.isDeleted)
        #expect(device.deletedBy == "admin")
    }
}

// MARK: - Tracking board

@Suite("Tracking board")
struct TrackingBoardTests {

    private func tracked(
        _ device: Device,
        at date: Date,
        note: String = "",
        by: String = "clerk",
        paid: Date? = nil
    ) -> Device {
        var copy = device
        copy.trackedAt = date
        copy.trackedBy = by
        copy.trackingNote = note
        copy.paidAt = paid
        return copy
    }

    private let epoch = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("Only tracked units reach the board")
    func excludesUntracked() {
        let board = TrackingGroup.build(from: [
            tracked(makeDevice(imei: "351687741460108", assignedTo: "KS"), at: epoch),
            makeDevice(imei: "356938035643809", assignedTo: "KS"),
        ])
        #expect(board.count == 1)
        #expect(board[0].count == 1)
    }

    @Test("Two spellings of one holder are one group, labelled as the record spells it")
    func foldsHolderCase() {
        let board = TrackingGroup.build(from: [
            tracked(makeDevice(imei: "351687741460108", assignedTo: "KS"), at: epoch),
            tracked(makeDevice(imei: "356938035643809", assignedTo: "ks"), at: epoch),
        ])
        #expect(board.count == 1)
        #expect(board[0].holder == "KS")
        #expect(board[0].count == 2)
    }

    @Test("Units nobody is carrying land in one group that always sorts last")
    func unassignedSortsLast() {
        let board = TrackingGroup.build(from: [
            // Newest, so it would head the board on recency alone.
            tracked(makeDevice(imei: "351687741460108"), at: epoch.addingTimeInterval(500)),
            tracked(makeDevice(imei: "356938035643809", assignedTo: "Dana"), at: epoch),
        ])
        #expect(board.map(\.holder) == ["Dana", unassignedHolder])
        #expect(board.last?.isUnassigned == true)
    }

    @Test("Two handsets sharing a number count as one line")
    func countsDistinctLines() {
        let group = TrackingGroup.build(from: [
            tracked(makeDevice(imei: "351687741460108", phone: "9725204786", assignedTo: "KS"), at: epoch),
            tracked(makeDevice(imei: "356938035643809", phone: "9725204786", assignedTo: "KS"), at: epoch),
            tracked(makeDevice(imei: "490154203237518", assignedTo: "KS"), at: epoch),
        ])[0]
        #expect(group.count == 3)
        #expect(group.withLine.count == 2)
        #expect(group.distinctLines == 1)
    }

    @Test("A group is settled only once everything with a line is paid")
    func reportsSettlement() {
        let unsettled = TrackingGroup.build(from: [
            tracked(makeDevice(imei: "351687741460108", phone: "9725204786", assignedTo: "KS"),
                    at: epoch, paid: epoch),
            tracked(makeDevice(imei: "356938035643809", phone: "9725204787", assignedTo: "KS"),
                    at: epoch),
        ])[0]
        #expect(unsettled.paid.count == 1)
        #expect(unsettled.unpaid.count == 1)
        #expect(!unsettled.isSettled)

        let settled = TrackingGroup.build(from: [
            tracked(makeDevice(imei: "351687741460108", phone: "9725204786", assignedTo: "KS"),
                    at: epoch, paid: epoch),
        ])[0]
        #expect(settled.isSettled)
    }

    @Test("A group of units with no line is never reported as settled")
    func lineLessGroupIsNotSettled() {
        let group = TrackingGroup.build(from: [
            tracked(makeDevice(imei: "351687741460108", assignedTo: "KS"), at: epoch),
        ])[0]
        #expect(group.withLine.isEmpty)
        #expect(!group.isSettled)
    }

    @Test("Holders order by recency, name, or size on request")
    func ordersGroups() {
        let devices = [
            tracked(makeDevice(imei: "351687741460108", assignedTo: "Zoe"),
                    at: epoch.addingTimeInterval(900)),
            tracked(makeDevice(imei: "356938035643809", assignedTo: "Ann"), at: epoch),
            tracked(makeDevice(imei: "490154203237518", assignedTo: "Ann"), at: epoch),
        ]
        #expect(TrackingGroup.build(from: devices, order: .recent).map(\.holder) == ["Zoe", "Ann"])
        #expect(TrackingGroup.build(from: devices, order: .name).map(\.holder) == ["Ann", "Zoe"])
        #expect(TrackingGroup.build(from: devices, order: .size).map(\.holder) == ["Ann", "Zoe"])
    }

    @Test("Within a group, the newest onto the board leads")
    func ordersDevices() {
        let group = TrackingGroup.build(from: [
            tracked(makeDevice(imei: "351687741460108", assignedTo: "KS"), at: epoch),
            tracked(makeDevice(imei: "356938035643809", assignedTo: "KS"),
                    at: epoch.addingTimeInterval(600)),
        ])[0]
        #expect(group.devices.first?.imei == "356938035643809")
        #expect(group.latestTrackedAt == epoch.addingTimeInterval(600))
    }

    @Test("The index tallies the board, its lines, and what is still to pay")
    func indexTallies() {
        let index = InventoryIndex(devices: [
            tracked(makeDevice(imei: "351687741460108", phone: "9725204786", assignedTo: "KS"),
                    at: epoch, paid: epoch),
            tracked(makeDevice(imei: "356938035643809", phone: "9725204787", assignedTo: "KS"),
                    at: epoch),
            makeDevice(imei: "490154203237518", phone: "9725204788"),
        ])
        #expect(index.trackedCount == 2)
        #expect(index.trackedPaidCount == 1)
        #expect(index.trackedUnpaidCount == 1)
        // The untracked unit's line is not one the board is watching.
        #expect(index.trackedLineCount == 2)
    }

    @Test("Tracking and payment survive the wire, and their absence means not set")
    func decodesFromWire() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let base = """
        "id":"7B1F8C2E-5D3A-4F6B-9C8D-1E2F3A4B5C6D","imei":"351687741460108",
        "model":"iphone_17_pro_max","activation":"active","blacklist":"clean",
        "storage":"gb_256","color":"blue","country":"USA","is_used":false,
        "lock_state":"unlocked","status":"not_installed","carrier":"","remark":"",
        "date_added":"2026-08-01T12:00:00Z"
        """

        let onBoard = try decoder.decode(Device.self, from: Data("""
        {\(base),"tracked_at":"2026-09-02T08:00:00Z","tracked_by":"clerk",
         "tracking_note":"bills on the 14th","paid_at":"2026-09-03T10:00:00Z","paid_by":"rae"}
        """.utf8))
        #expect(onBoard.isTracked)
        #expect(onBoard.trackedBy == "clerk")
        #expect(onBoard.trackingNote == "bills on the 14th")
        #expect(onBoard.isPaid)
        #expect(onBoard.paidBy == "rae")

        // A server or cache predating the board omits the keys entirely, which
        // has to read as "not tracked" rather than failing the whole payload.
        let older = try decoder.decode(Device.self, from: Data("{\(base)}".utf8))
        #expect(!older.isTracked)
        #expect(!older.isPaid)
        #expect(older.trackingNote.isEmpty)
    }

    @Test("An ordinary edit never carries tracking or payment")
    func writePayloadOmitsBoardFields() {
        let device = tracked(
            makeDevice(imei: "351687741460108"), at: epoch, note: "watch", paid: epoch
        )
        let payload = device.writePayload
        #expect(payload["tracked_at"] == nil)
        #expect(payload["tracked_by"] == nil)
        #expect(payload["tracking_note"] == nil)
        #expect(payload["paid_at"] == nil)
        #expect(payload["paid_by"] == nil)
    }
}

// MARK: - Audit trail

@Suite("Device events")
struct DeviceEventTests {

    private func decode(_ json: String) throws -> DeviceEvent {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(DeviceEvent.self, from: Data(json.utf8))
    }

    @Test("Decodes a diff with mixed value types and renders it readably")
    func decodesDiff() throws {
        let event = try decode("""
        {"id":7,"device_id":null,"imei":"351687741460108","event":"updated",
         "actor_id":null,"actor_username":"clerk",
         "changes":{"remark":{"from":"new in box","to":"opened"},
                    "is_used":{"from":false,"to":true},
                    "claimed_at":{"from":null,"to":"2026-09-01T09:30:00+00:00"}},
         "detail":"","created_at":"2026-09-01T09:31:00Z"}
        """)
        #expect(event.kind == .updated)
        #expect(event.title == "Edited")
        #expect(event.actorDisplay == "@clerk")

        let lines = Dictionary(uniqueKeysWithValues: event.changeLines.map { ($0.field, $0) })
        #expect(lines["Remark"]?.from == "new in box" && lines["Remark"]?.to == "opened")
        #expect(lines["Used"]?.from == "No" && lines["Used"]?.to == "Yes")
        #expect(lines["Claimed on"]?.from == "—")
        #expect(lines["Claimed on"]?.to.contains("2026") == true)
    }

    @Test("A single-field edit names the field in its title")
    func singleFieldTitle() throws {
        let event = try decode("""
        {"id":1,"device_id":null,"imei":"","event":"updated","actor_id":null,"actor_username":"",
         "changes":{"lock_state":{"from":"locked","to":"unlocked"}},"detail":"","created_at":"2026-09-01T09:31:00Z"}
        """)
        #expect(event.title == "Edited SIM lock")
        #expect(event.actorDisplay == "system")
    }

    @Test("An event kind this build has never seen still decodes")
    func unknownKindFallsBack() throws {
        let event = try decode("""
        {"id":1,"device_id":null,"imei":"","event":"teleported","actor_id":null,"actor_username":"x",
         "changes":{},"detail":"","created_at":"2026-09-01T09:31:00Z"}
        """)
        #expect(event.kind == .unknown)
        #expect(event.title == "Changed")
    }
}

// MARK: - Saved views

@Suite("Saved views")
struct SavedViewTests {

    @Test("A query survives the trip to JSON and back")
    func queryRoundTrips() throws {
        var query = DeviceQuery()
        query.searchText = "status:installed"
        query.statuses = [.installed]
        query.sort = .billingCycle
        query.sortAscending = true
        query.groupBy = .assignee

        let object = query.jsonObject
        #expect(!object.isEmpty)
        let data = try JSONSerialization.data(withJSONObject: object)
        #expect(try JSONDecoder().decode(DeviceQuery.self, from: data) == query)
    }

    @Test("A view with a query from the future keeps its name and falls back to an empty query")
    func unknownQueryFallsBack() throws {
        let json = """
        {"id":"7B1F8C2E-5D3A-4F6B-9C8D-1E2F3A4B5C6D","name":"Installed","position":2,
         "query":{"sort":"holographic"},
         "created_at":"2026-09-01T09:00:00Z","updated_at":"2026-09-01T09:00:00Z"}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let view = try decoder.decode(SavedView.self, from: Data(json.utf8))
        #expect(view.name == "Installed")
        #expect(view.position == 2)
        #expect(view.query == DeviceQuery())
    }
}

// MARK: - Billing cycles

@Suite("Billing cycles")
struct BillingDueTests {

    @Test("Due soon and recently missed cycles are reported, soonest first; the rest are not")
    func windowAndOrder() {
        let now = Date(timeIntervalSince1970: 1_756_700_000) // 2026-09-01
        func device(_ imei: String, dueInDays: Int?) -> Device {
            var device = makeDevice(imei: imei)
            device.billingCycleAt = dueInDays.map { now.addingTimeInterval(Double($0) * 86_400) }
            return device
        }
        let index = InventoryIndex(devices: [
            device("351687741460108", dueInDays: 3),
            device("356938035643809", dueInDays: -2),
            device("490154203237518", dueInDays: 60),
            device("352099001761481", dueInDays: nil),
            device("357805023984942", dueInDays: 0),
        ])

        let due = index.billingDue(within: 14, overdueDays: 30, now: now)
        #expect(due.map(\.daysUntil) == [-2, 0, 3])
        #expect(due.first?.isOverdue == true)
        #expect(due.map(\.relativeText) == ["2 days overdue", "Today", "In 3 days"])
    }

    @Test("Sorting by billing cycle puts units without a date last either way")
    func sortPutsUndatedLast() {
        var soon = makeDevice(imei: "351687741460108")
        soon.billingCycleAt = Date(timeIntervalSince1970: 1_756_700_000)
        var later = makeDevice(imei: "356938035643809")
        later.billingCycleAt = Date(timeIntervalSince1970: 1_756_900_000)
        let undated = makeDevice(imei: "490154203237518")

        var query = DeviceQuery()
        query.sort = .billingCycle
        query.sortAscending = true
        let index = InventoryIndex(devices: [undated, later, soon])
        let ascending = QueryEngine.run(query, on: index).groups.flatMap(\.devices).map(\.imei)
        #expect(ascending == [soon.imei, later.imei, undated.imei])
    }
}

// MARK: - iPhone 18 / Duo

@Suite("iPhone 18 Pro, Pro Max and Duo")
struct IPhone18Tests {

    @Test("Parses the 2026 models without colliding with Samsung")
    func models() {
        #expect(DeviceModel.parse("iPhone 18 Pro Max") == .iPhone18ProMax)
        #expect(DeviceModel.parse("18 PM") == .iPhone18ProMax)
        #expect(DeviceModel.parse("iPhone 18 Pro") == .iPhone18Pro)
        #expect(DeviceModel.parse("iPhone Duo") == .iPhoneDuo)
        #expect(DeviceModel.parse("iphone_duo") == .iPhoneDuo)
        // Samsung's dual-SIM "DUOS" must stay a Galaxy.
        #expect(DeviceModel.parse("Galaxy S25 Ultra Duos") == .galaxyS25Ultra)
        #expect(DeviceModel.parse("Z Fold 7") == .galaxyZFold7)
        #expect(DeviceModel.iPhoneDuo.make == .apple)
        #expect(DeviceModel.iPhoneDuo.isFoldable)
    }

    @Test("Wire values match the API")
    func wire() {
        #expect(DeviceModel.iPhone18ProMax.rawValue == "iphone_18_pro_max")
        #expect(DeviceModel.iPhoneDuo.rawValue == "iphone_duo")
        #expect(DeviceColor.starWhite.rawValue == "star_white")
        #expect(DeviceColor.nightSky.rawValue == "night_sky")
    }

    @Test("Catalogue offers only real combinations")
    func catalogue() {
        #expect(Set(DeviceModel.iPhone18Pro.finishes) == [.black, .silver, .glacier, .burgundy])
        #expect(DeviceModel.iPhone18ProMax.finishes == DeviceModel.iPhone18Pro.finishes)
        #expect(Set(DeviceModel.iPhoneDuo.finishes) == [.starWhite, .nightSky])
        #expect(DeviceModel.iPhoneDuo.storageTiers == [.gb256, .gb512, .tb1, .tb2])
        #expect(!DeviceModel.iPhone18Pro.storageTiers.contains(.gb128))
    }

    @Test("Moving a record to a new model keeps finish and capacity coherent")
    func fitting() {
        // Black and Space Black swap across generations.
        #expect(DeviceModel.iPhone18Pro.fitting(DeviceColor.spaceBlack) == .black)
        #expect(DeviceModel.iPhone17Pro.fitting(DeviceColor.black) == .spaceBlack)
        // A finish the model doesn't ship in moves to its first one.
        #expect(DeviceModel.iPhoneDuo.fitting(DeviceColor.orange) == .starWhite)
        // Never invents a finish or a capacity where none was recorded.
        #expect(DeviceModel.iPhone18Pro.fitting(DeviceColor.unknown) == .unknown)
        #expect(DeviceModel.iPhone18Pro.fitting(StorageTier.unknown) == .unknown)
        #expect(DeviceModel.iPhone18Pro.fitting(StorageTier.gb128) == .gb256)
    }

    @Test("A bare 'black' is settled by the model")
    func black() {
        #expect(DeviceColor.parse("Black", model: .iPhone18Pro) == .black)
        #expect(DeviceColor.parse("Black", model: .iPhone17Pro) == .spaceBlack)
        #expect(DeviceColor.parse("Glacier") == .glacier)
        #expect(DeviceColor.parse("Sky White") == .starWhite)
    }
}

// MARK: - IMEI record checks

@Suite("IMEI record checks")
struct IMEIRecordCheckTests {

    private let payload = """
    {"id":"6f1c3c2e-1b7a-4a0e-9d55-3f0c2b9a8e11","device_id":null,"query":"356735111052198",
     "service_id":1,"service_title":"Apple Basic Info","provider_check_id":"x","provider_order_id":"",
     "status":"successful","amount":"0.06","model_description":"IPHONE 18 PRO GLACIER 512GB-USA",
     "blacklist_status":"Clean","sim_lock":"Locked","find_my":"Off","icloud_status":"","us_block_status":"",
     "carrier":"AT&T USA","purchase_country":"","warranty_status":"",
     "properties":{"fmiOn":false,"apple/region":"AT&T USA","simLock":true},
     "requested_by":"admin","processed_at":null,"created_at":"2026-11-04T12:00:00.123456Z",
     "updated_at":"2026-11-04T12:00:00.123456Z","is_final":true,"reused":false,
     "suggested":{"blacklist":"clean","lock_state":"locked"}}
    """

    private func decode(_ json: String) throws -> IMEIRecordCheck {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            return try Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(raw)
        }
        return try decoder.decode(IMEIRecordCheck.self, from: Data(json.utf8))
    }

    @Test("Decodes the server's shape")
    func decodes() throws {
        let check = try decode(payload)
        #expect(check.status == .successful)
        #expect(check.amount == "0.06")
        #expect(check.properties["apple/region"] == .string("AT&T USA"))
        // Only reported facts become rows.
        #expect(check.facts.map(\.label) == ["Model", "Blacklist", "SIM lock", "Find My", "Carrier"])
    }

    @Test("An unknown provider status reads as still running")
    func unknownStatus() throws {
        let check = try decode(payload.replacingOccurrences(of: "\"successful\"", with: "\"brand_new\""))
        #expect(check.status == .processing)
    }

    @Test("Applying suggestions changes only blacklist and lock")
    func applying() throws {
        let check = try decode(payload)
        var device = makeDevice(model: .iPhone18Pro)
        device.blacklist = .unknown
        device.lock = .unlocked
        let updated = check.applying(to: device)
        #expect(updated.blacklist == .clean)
        #expect(updated.lock == .locked)
        #expect(updated.model == device.model)
        #expect(updated.imei == device.imei)
    }

    @Test("Raw keys read as words")
    func humanize() {
        #expect(IMEIRecordCheck.humanize("usaBlockStatus") == "Usa block status")
        #expect(IMEIRecordCheck.humanize("apple/region") == "Apple region")
    }
}


// MARK: - Samsung lineup

@Suite("Samsung lineup")
struct SamsungLineupTests {

    @Test("Parses every generation, most specific first")
    func models() {
        #expect(DeviceModel.parse("Galaxy S26 FE") == .galaxyS26FE)
        #expect(DeviceModel.parse("Z Fold8 Ultra") == .galaxyZFold8Ultra)
        #expect(DeviceModel.parse("Galaxy Z Fold 8") == .galaxyZFold8)
        #expect(DeviceModel.parse("Z Flip 8") == .galaxyZFlip8)
        #expect(DeviceModel.parse("Galaxy Z Flip7 FE") == .galaxyZFlip7FE)
        #expect(DeviceModel.parse("Z Flip 7") == .galaxyZFlip7)
        #expect(DeviceModel.parse("Galaxy S25 Edge") == .galaxyS25Edge)
        #expect(DeviceModel.parse("Galaxy S25 FE") == .galaxyS25FE)
        #expect(DeviceModel.parse("Z Fold") == .galaxyZFold)
        #expect(DeviceModel.galaxyZFold8Ultra.make == .samsung)
        #expect(DeviceModel.galaxyZFold8Ultra.rawValue == "galaxy_z_fold8_ultra")
    }

    @Test("Samsung finishes parse whole before the loose Apple rules")
    func colors() {
        #expect(DeviceColor.parse("Titanium Silverblue") == .titaniumSilverblue)
        #expect(DeviceColor.parse("Silver Shadow") == .silverShadow)
        #expect(DeviceColor.parse("Jet Black") == .jetblack)
        #expect(DeviceColor.parse("Silver") == .silver)
        #expect(DeviceColor.parse("Titanium") == .titanium)
        #expect(DeviceColor.titaniumWhitesilver.rawValue == "titanium_whitesilver")
    }

    @Test("Catalogued Samsung models record a finish; others don't")
    func catalogue() {
        #expect(DeviceModel.galaxyS26Ultra.recordsFinish)
        #expect(!DeviceModel.galaxyZFold.recordsFinish)
        #expect(!DeviceModel.pixel10.recordsFinish)
        #expect(DeviceModel.galaxyS26Ultra.storageTiers == [.gb256, .gb512, .tb1])
        #expect(DeviceModel.galaxyZFlip7FE.finishes == [.black, .white])
        // A model with no palette records no finish rather than a guess.
        #expect(DeviceModel.pixel10.fitting(DeviceColor.silver) == .unknown)
    }

    @Test("'Black' resolves to the model's own black")
    func black() {
        #expect(DeviceColor.parse("Black", model: .galaxyZFold7) == .jetblack)
        #expect(DeviceColor.parse("Black", model: .galaxyS26) == .black)
        #expect(DeviceModel.galaxyZFold7.fitting(DeviceColor.spaceBlack) == .jetblack)
    }
}

@Suite("Previously tracked")
struct TrackingHistoryTests {

    private let payload = """
    {"id":"0b8f2f8e-5d0c-4f7e-9a7e-2a8c7f0c1d11","device_id":null,"imei":"351687741460108",
     "make":"samsung","model":"galaxy_s25_ultra","phone_number":"9725550101",
     "iccid":"8901260000000000011","assigned_to":"Moe","holder":"Moe","note":"bill",
     "tracked_at":"2026-10-01T09:00:00.000001Z","tracked_by":"clerk",
     "released_at":"2026-11-01T09:00:00.000001Z","released_by":"clerk",
     "paid_at":"2026-10-15T09:00:00.000001Z","paid_by":"clerk",
     "is_open":false,"is_paid":true,"has_line":true}
    """

    private func decode(_ json: String) throws -> TrackingStint {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            return try Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(raw)
        }
        return try decoder.decode(TrackingStint.self, from: Data(json.utf8))
    }

    @Test("Decodes the server's shape")
    func decodes() throws {
        let stint = try decode(payload)
        #expect(stint.deviceID == nil)
        #expect(stint.isPaid && stint.hasLine && !stint.isOpen)
        #expect(stint.formattedIMEI == "35 168774 146010 8")
        #expect(stint.modelName == DeviceModel.galaxyS25Ultra.displayName)
        #expect(stint.releasedAt != nil)
    }

    @Test("Missing flags fall back to the dates")
    func fallbacks() throws {
        let stint = try decode("""
        {"id":"0b8f2f8e-5d0c-4f7e-9a7e-2a8c7f0c1d12","tracked_at":"2026-10-01T09:00:00.000001Z",
         "released_at":null,"paid_at":null,"model":"some_future_phone"}
        """)
        #expect(stint.isOpen && !stint.isPaid && !stint.hasLine)
        #expect(stint.modelName == "some_future_phone")
    }

    @Test("Board stages filter rather than partition")
    func stages() {
        var paidInstalled = makeDevice(status: .installed)
        paidInstalled.paidAt = Date()
        let open = makeDevice(status: .notInstalled)
        #expect(TrackingView.Stage.installed.includes(paidInstalled))
        #expect(TrackingView.Stage.paid.includes(paidInstalled))
        #expect(!TrackingView.Stage.open.includes(paidInstalled))
        #expect(TrackingView.Stage.open.includes(open))
        #expect(TrackingView.Stage.all.includes(open))
    }
}

// MARK: - IMEI Check lookup

@Suite struct IMEICheckIdentifierTests {
    @Test func normalizesPastedSeparators() {
        #expect(IMEICheckIdentifier.normalize(" 35-168774 146.0108 ") == "351687741460108")
        #expect(IMEICheckIdentifier.normalize("f2lx/9abc12") == "F2LX9ABC12")
    }

    @Test func acceptsValidIMEIAndSerials() {
        #expect(IMEICheckIdentifier.problem("351687741460108") == nil)
        #expect(IMEICheckIdentifier.problem("F2LX9ABC12") == nil)
        #expect(IMEICheckIdentifier.problem("") == nil)
    }

    @Test func refusesWhatTheServerWouldRefuse() {
        #expect(IMEICheckIdentifier.problem("35168774146010")?.contains("15 digits") == true)
        #expect(IMEICheckIdentifier.problem("351687741460109")?.contains("checksum") == true)
        #expect(IMEICheckIdentifier.problem("ABC12") != nil)
        #expect(IMEICheckIdentifier.problem("F2LX9ABC12F2LX9") != nil)
    }

    @Test func decodesDiagnosisFromAnOlderServer() throws {
        // No key_problems, no account: both are optional on older servers.
        let json = Data("""
        {"configured":true,"key_hint":"ab…yz","base_url":"https://api.imeicheck.net/v1",
         "outbound_ip":"203.0.113.7","ok":false,"code":"ip_not_allowed","message":"Add the IP."}
        """.utf8)
        let report = try JSONDecoder().decode(IMEICheckDiagnosis.self, from: json)
        #expect(report.outboundIP == "203.0.113.7")
        #expect(report.keyProblems == nil)
        #expect(report.balance == nil)
    }
}

// MARK: - Adaptive layout

@Suite struct LayoutWidthTests {
    /// Point widths from the iPhone Duo spec (cover ≈ 466 pt, inner ≈ 951 pt
    /// open), alongside the phones and tablets the app already ran on.
    @Test func bandsFollowAvailableWidthNotTheDevice() {
        #expect(LayoutWidth(width: 375) == .compact)   // iPhone SE / mini
        #expect(LayoutWidth(width: 440) == .compact)   // Pro Max portrait
        #expect(LayoutWidth(width: 466) == .compact)   // Duo folded, cover display
        #expect(LayoutWidth(width: 867) == .regular)   // Duo open, inside its safe area
        #expect(LayoutWidth(width: 951) == .regular)   // Duo open, full width
        #expect(LayoutWidth(width: 820) == .regular)   // iPad portrait
        #expect(LayoutWidth(width: 1180) == .expanded) // iPad landscape
    }

    @Test func onlyCompactStaysSingleColumn() {
        #expect(LayoutWidth.compact.cardColumns == 1)
        #expect(LayoutWidth.regular.cardColumns == 2)
        #expect(LayoutWidth.expanded.cardColumns == 2)
    }
}

// MARK: - IMEI Check lookup by line or SIM

/// Same cases as the web app's tests/imeiLookup.test.mjs, so the two read an
/// input the same way.
@Suite struct IMEILookupTests {
    private func kind(_ raw: String) -> IMEILookup.Kind? { IMEILookup.classify(raw).lookup?.kind }
    private func value(_ raw: String) -> String? { IMEILookup.classify(raw).lookup?.value }

    @Test func readsEachKindHoweverItIsPasted() {
        #expect(kind("35 168774 146010 8") == .imei)
        #expect(kind("f2lx-9abc12") == .serial)
        #expect(value("f2lx-9abc12") == "F2LX9ABC12")
        #expect(kind("8901 2600 0000 0000 029") == .iccid)
        #expect(value("8901-2600-0000-0000-029") == "8901260000000000029")
        #expect(kind("89012600000000000291") == .iccid)
        #expect(kind("469-555-0142") == .phone)
        #expect(value("+1 (469) 555-0142") == "4695550142")
        #expect(value("14695550142") == "4695550142")
    }

    @Test func saysWhyAnInputCannotBeLookedUp() {
        #expect(IMEILookup.classify("351687741460109").problem?.contains("checksum") == true)
        #expect(IMEILookup.classify("1234567890123456789").problem?.contains("starts with 89") == true)
        #expect(IMEILookup.classify("12345").problem?.contains("5 digits") == true)
        #expect(IMEILookup.classify("AB12").problem?.contains("serial") == true)
        #expect(IMEILookup.classify("   ").lookup == nil)
        #expect(IMEILookup.classify("   ").problem == nil)
    }

    @Test func resolvesALineOrSIMToTheUnitsCarryingIt() {
        let a = makeDevice(imei: "351687741460108", phone: "4695550142", iccid: "8901260000000000029")
        let b = makeDevice(imei: "356735111052321", phone: "4695550142")
        let c = makeDevice(imei: "356735111052339", iccid: "8901260000000000037")
        let devices = [a, b, c]
        func ids(_ raw: String) -> [UUID] {
            IMEILookup.classify(raw).lookup?.devices(in: devices).map(\.id) ?? []
        }

        #expect(ids("(469) 555-0142") == [a.id, b.id])  // a line on two handsets
        #expect(ids("8901 2600 0000 0000 029") == [a.id])
        #expect(ids("8901260000000000037") == [c.id])
        #expect(ids("469-555-0199").isEmpty)
        #expect(IMEILookup.checkIdentifier(for: a) == "351687741460108")
        #expect(IMEILookup.classify("4695550142").lookup?.formatted == "469-555-0142")
    }

    @Test func historyOnlyFiltersByAWholeNumber() {
        var filter = IMEIHistoryModel.Filter()
        filter.phone = "469-555"
        #expect(filter.query.phone == nil)   // half a number doesn't filter, or refetch
        filter.phone = "469-555-0142"
        #expect(filter.query.phone == "4695550142")
        filter.iccid = "8901 2600 0000 0000 029"
        #expect(filter.query.iccid == "8901260000000000029")
    }
}

@Suite("Versions and releases")
@MainActor
struct ReleaseTests {

    @Test("The newest release note is the release line being built")
    func notesMatchVersion() {
        // Bumping MARKETING_VERSION without writing its notes (or the other way
        // round) is exactly the drift Account → Releases exists to prevent.
        #expect(ReleaseNote.app.first?.version == AppVersion.releaseLine(of: AppVersion.marketing))
    }

    @Test("Release notes are newest first, unique and not empty")
    func notesAreOrdered() {
        let versions = ReleaseNote.app.map(\.version)
        #expect(Set(versions).count == versions.count)
        #expect(versions == versions.sorted { $0.compare($1, options: .numeric) == .orderedDescending })
        let dates = ReleaseNote.app.map(\.date)
        #expect(dates == dates.sorted(by: >))
        #expect(ReleaseNote.app.allSatisfy { !$0.changes.isEmpty })
    }

    @Test("The client header names the platform and build")
    func clientHeader() {
        #expect(AppVersion.clientHeader.hasPrefix("ios/") || AppVersion.clientHeader.hasPrefix("macos/"))
        #expect(AppVersion.clientHeader.hasSuffix("(\(AppVersion.build))"))
        #expect(AppVersion.releaseLine(of: "1.2.57") == "1.2")
        #expect(AppVersion.releaseLine(of: "1.2") == "1.2")
    }

    @Test("Decodes the API's release notes")
    func decodesReleases() throws {
        let json = Data("""
        {"api": {"service": "iRecord API", "version": "1.2.0", "commit": "3f2a9c1d8e4b",
                 "branch": "main", "started_at": "2026-12-14T18:00:00.123456Z"},
         "clients": [{"platform": "web", "version": "1.1.0+3f2a9c1",
                      "last_seen": "2026-12-14T18:05:00Z"}],
         "releases": [{"version": "1.2.0", "date": "2026-12-14", "title": "Search",
                       "changes": [{"kind": "added", "text": "ICCID search"}]}]}
        """.utf8)
        let payload = try APIClient.decoder.decode(APIReleases.self, from: json)
        #expect(payload.api.label == "1.2.0 (3f2a9c1)")
        #expect(payload.clients.first?.platformName == "Web")
        #expect(payload.releases.first?.changes.first?.kind == .added)
        #expect(payload.releases.first?.displayDate.contains("14") == true)
    }

    @Test("An API too old to report its start time still decodes")
    func decodesOlderVersion() throws {
        let json = Data(#"{"service": "iRecord API", "version": "1.2.0", "commit": "", "branch": ""}"#.utf8)
        let version = try APIClient.decoder.decode(APIVersionInfo.self, from: json)
        #expect(version.startedAt == nil)
        #expect(version.label == "1.2.0")
    }
}
