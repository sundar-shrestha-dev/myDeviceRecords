//
//  SampleData.swift
//  myDeviceRecords
//
//  Offline records for previews and for the empty-state "load sample data"
//  action. Also the CSV reader used by import.
//

import Foundation

enum SampleData {

    /// Parses the bundled `phone_data.csv` if present, otherwise falls back to
    /// a small hand-written set so previews always have something to show.
    static func devices() -> [Device] {
        if let url = Bundle.main.url(forResource: "phone_data", withExtension: "csv"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            let parsed = CSVReader.devices(from: text)
            if !parsed.isEmpty { return parsed }
        }
        return fallback
    }

    private static var fallback: [Device] {
        let now = Date()
        func record(
            _ imei: String, _ model: DeviceModel, _ status: DeviceStatus,
            _ storage: StorageTier, _ color: DeviceColor,
            make: DeviceMake? = nil,
            blacklist: BlacklistState = .clean, country: String = "USA",
            used: Bool = false, lock: LockState = .unlocked,
            carrier: String = "", remark: String = "",
            phone: String = "", iccid: String = "", assignedTo: String = "",
            primary: Bool = false,
            reward: RewardState = .free, claimedBy: String = "",
            claimReference: String = "", nonUS: Bool = false,
            daysAgo: Double
        ) -> Device {
            Device(
                imei: imei, make: make ?? model.make, model: model, activation: .active,
                blacklist: blacklist, storage: storage, color: color, country: country,
                isUsed: used, lock: lock, status: status, carrier: carrier, remark: remark,
                dateAdded: now.addingTimeInterval(-daysAgo * 86_400),
                phoneNumber: phone, iccid: iccid, assignedTo: assignedTo, isPrimary: primary,
                rewardState: reward, claimedBy: claimedBy, claimReference: claimReference,
                claimedAt: reward == .claimed ? now.addingTimeInterval(-daysAgo * 86_400) : nil,
                isNonUS: nonUS
            )
        }

        return [
            // Apple sheet — no line, no holder, reward pipeline untouched.
            record("351687741460108", .iPhone17ProMax, .claimedTMobile, .gb512, .blue, used: true, daysAgo: 1),
            record("357431264701539", .iPhone17ProMax, .installed, .gb512, .orange, daysAgo: 3),
            record("355190204867956", .iPhone17ProMax, .notInstalled, .tb1, .silver, daysAgo: 5),
            record("353621718999143", .iPhone17Air, .notInstalled, .gb256, .spaceBlack, daysAgo: 8),
            record("358419944925460", .iPhone17ProMax, .blacklisted, .gb512, .blue,
                   blacklist: .blacklisted, remark: "Do Not Use !", daysAgo: 11),
            record("352355705539874", .iPadProM5, .notInstalled, .tb2, .spaceBlack,
                   blacklist: .unknown, remark: "Verizon issue", daysAgo: 14),
            record("352355700833256", .iPadProM5, .inProgress, .tb2, .spaceBlack, country: "UK", daysAgo: 17),
            record("35235570060728", .iPadProM5, .notInstalled, .tb1, .spaceBlack, daysAgo: 20),
            record("351046976044543", .iPhone17ProMax, .claimedVerizon, .gb512, .silver,
                   lock: .locked, carrier: "AT&T", remark: "Ready", daysAgo: 23),
            record("355402754133816", .iPhone17Pro, .notInstalled, .tb1, .orange,
                   country: "China", nonUS: true, daysAgo: 26),
            record("358112931481684", .iPadPro11M5, .claimedATT, .tb2, .silver, daysAgo: 29),
            record("356364248084311", .iPhone17ProMax, .installed, .tb1, .silver, country: "", daysAgo: 33),

            // Non-Apple sheet — a complete four-unit claim under one holder.
            record("356938035643809", .galaxyS25Ultra, .installed, .gb512, .unknown,
                   carrier: "T-Mobile", phone: "2146560281", iccid: "8901260123456789012",
                   assignedTo: "R. Adhikari", primary: true,
                   reward: .claimed, claimedBy: "R. Adhikari", claimReference: "TM-4417", daysAgo: 6),
            record("351824079462731", .galaxyS25, .installed, .gb256, .unknown,
                   carrier: "T-Mobile", phone: "9725204786", iccid: "8901260123456789013",
                   assignedTo: "R. Adhikari",
                   reward: .claimed, claimedBy: "R. Adhikari", claimReference: "TM-4417", daysAgo: 6),
            record("353917284650192", .galaxyZFlip, .installed, .gb256, .unknown,
                   carrier: "T-Mobile", phone: "3099433200", iccid: "8901260123456789014",
                   assignedTo: "R. Adhikari",
                   reward: .claimed, claimedBy: "R. Adhikari", claimReference: "TM-4417", daysAgo: 6),
            record("354628193705284", .pixel10Pro, .installed, .gb256, .unknown,
                   carrier: "T-Mobile", phone: "9038159708",
                   assignedTo: "R. Adhikari",
                   reward: .claimed, claimedBy: "R. Adhikari", claimReference: "TM-4417", daysAgo: 6),

            // A short claim — three units where four are expected, so the
            // Claims tab has something that needs a human on first launch.
            record("357802461938475", .galaxyS25Plus, .inProgress, .gb512, .unknown,
                   phone: "4692280154", iccid: "8901260123456789015",
                   assignedTo: "S. Thapa", primary: true,
                   reward: .reserved, claimedBy: "S. Thapa", claimReference: "TM-4418", daysAgo: 4),
            record("352471806593281", .galaxyZFold, .notInstalled, .unknown, .unknown,
                   assignedTo: "S. Thapa",
                   reward: .reserved, claimedBy: "S. Thapa", claimReference: "TM-4418", daysAgo: 4),
            record("358294017463829", .pixel10, .notInstalled, .gb128, .unknown,
                   assignedTo: "S. Thapa",
                   reward: .reserved, claimedBy: "S. Thapa", claimReference: "TM-4418", daysAgo: 4),

            // A claim holding a unit that went blacklisted after the fact —
            // the case the availability split exists to catch.
            record("359138204758361", .galaxyS25Ultra, .installed, .gb512, .unknown,
                   blacklist: .blacklisted, phone: "2145559911",
                   assignedTo: "B. Gurung",
                   reward: .claimed, claimedBy: "B. Gurung", claimReference: "AT-9021", daysAgo: 9),
            record("356719038462057", .galaxyS25, .installed, .gb256, .unknown,
                   blacklist: .previouslyClaimed, phone: "2145559912",
                   assignedTo: "B. Gurung",
                   reward: .claimed, claimedBy: "B. Gurung", claimReference: "AT-9021", daysAgo: 9),
        ]
    }
}

// MARK: - CSV

enum CSVReader {

    /// Reads the spreadsheet export into records, normalizing the free-text
    /// columns on the way in.
    static func devices(from text: String) -> [Device] {
        let rows = parse(text)
        guard let header = rows.first else { return [] }

        // Column name → position, first occurrence winning: the sheet ends in
        // unnamed empty columns and can repeat a header.
        var columns: [String: Int] = [:]
        for (position, name) in header.enumerated() {
            let key = name.trimmed.lowercased()
            if !key.isEmpty, columns[key] == nil { columns[key] = position }
        }

        /// First alias that resolves to a populated column wins, so the Apple
        /// and non-Apple sheets can be read by the same pass.
        func field(_ row: [String], _ names: String...) -> String {
            for name in names {
                guard let position = columns[name], position < row.count else { continue }
                let value = row[position].trimmed
                if !value.isEmpty { return value }
            }
            return ""
        }

        let body = rows.dropFirst().filter { !field($0, "imei").isEmpty }
        let now = Date()

        return body.enumerated().map { offset, row in
            var notes = [field(row, "remark"), field(row, "installed")]
                .filter { !$0.isEmpty }

            let country = field(row, "country")
            let model = DeviceModel.parse(field(row, "model"))
            let makeCell = field(row, "make", "brand", "manufacturer")
            let make = makeCell.isEmpty ? model.make : DeviceMake.parse(makeCell)

            // The second-IMEI column carries a serial on some Samsung rows
            // (R5CY54T6VRK); route by shape rather than trusting the header.
            let secondary = field(row, "imei2", "imei 2", "second imei")
            let secondaryDigits = secondary.filter(\.isNumber)
            let isSecondIMEI = secondaryDigits.count >= 14 && secondaryDigits.count == secondary.count
            let imei2 = isSecondIMEI ? IMEI.normalize(secondary) : ""
            let serial = isSecondIMEI ? "" : secondary.uppercased()

            // In this column "*" marks the primary line rather than meaning
            // "yes"; anything else in it is worth keeping as a note.
            let primaryCell = field(row, "primary")
            let isPrimary = ["*", "y", "yes", "true", "primary", "1"]
                .contains(primaryCell.lowercased())
            if !primaryCell.isEmpty, !isPrimary { notes.append("primary: \(primaryCell)") }

            let holder = field(row, "user", "assigned to", "assigned")
            let rewardCell = field(row, "reward state", "reward", "claim state")
            let isUsed = field(row, "used").lowercased() == "yes"
            // A holder plus a "Used" mark is how the non-Apple sheet records a
            // unit already spent on a claim.
            let reward: RewardState = if !rewardCell.isEmpty {
                RewardState.parse(rewardCell)
            } else if isUsed && !holder.isEmpty {
                .claimed
            } else {
                .free
            }

            return Device(
                imei: IMEI.normalize(field(row, "imei")),
                make: make,
                model: model,
                activation: .parse(field(row, "activation status")),
                blacklist: .parse(field(row, "blacklist")),
                storage: .parse(field(row, "storage")),
                color: .parse(field(row, "color")),
                country: country.isEmpty ? "Unknown" : country,
                isUsed: isUsed,
                lock: .parse(field(row, "locked")),
                status: .parse(field(row, "status")),
                carrier: field(row, "carrier"),
                remark: notes.joined(separator: " · "),
                // Spread across the recent past so "newest first" has a shape;
                // sheet order stands in for recency.
                dateAdded: now.addingTimeInterval(-Double(body.count - offset) * 1.25 * 86_400),
                imei2: imei2,
                serialNumber: serial,
                phoneNumber: Phone.normalize(field(row, "number", "phone", "phone number")),
                iccid: Phone.normalizeICCID(field(row, "iccid", "sim")),
                assignedTo: holder,
                isPrimary: isPrimary,
                rewardState: reward,
                claimedBy: reward == .free ? "" : holder,
                isNonUS: ["yes", "y", "true", "1"]
                    .contains(field(row, "non us", "non-us", "international").lowercased())
            )
        }
    }

    /// Minimal RFC-4180 reader: honours quoted fields containing commas,
    /// newlines, and escaped ("") quotes.
    static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var iterator = text.makeIterator()
        var pending: Character?

        func commitField() { row.append(field); field = "" }
        func commitRow() {
            commitField()
            if !(row.count == 1 && row[0].trimmed.isEmpty) { rows.append(row) }
            row = []
        }

        while let character = pending ?? iterator.next() {
            pending = nil

            if inQuotes {
                if character == "\"" {
                    if let next = iterator.next() {
                        if next == "\"" { field.append("\"") } else { inQuotes = false; pending = next }
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(character)
                }
                continue
            }

            // Match on `isNewline`, not "\n": Swift treats a CRLF pair as a
            // single grapheme cluster, so comparing against "\n" misses it and
            // the entire file collapses into one row.
            if character == "\"" {
                inQuotes = true
            } else if character == "," {
                commitField()
            } else if character.isNewline {
                commitRow()
            } else {
                field.append(character)
            }
        }

        if !field.isEmpty || !row.isEmpty { commitRow() }
        return rows
    }
}
