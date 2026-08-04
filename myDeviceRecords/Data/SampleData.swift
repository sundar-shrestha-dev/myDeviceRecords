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
        func make(
            _ imei: String, _ model: DeviceModel, _ status: DeviceStatus,
            _ storage: StorageTier, _ color: DeviceColor,
            blacklist: BlacklistState = .clean, country: String = "USA",
            used: Bool = false, lock: LockState = .unlocked,
            carrier: String = "", remark: String = "", daysAgo: Double
        ) -> Device {
            Device(
                imei: imei, model: model, activation: .active, blacklist: blacklist,
                storage: storage, color: color, country: country, isUsed: used,
                lock: lock, status: status, carrier: carrier, remark: remark,
                dateAdded: now.addingTimeInterval(-daysAgo * 86_400)
            )
        }

        return [
            make("351687741460108", .iPhone17ProMax, .claimedTMobile, .gb512, .blue, used: true, daysAgo: 1),
            make("357431264701539", .iPhone17ProMax, .installed, .gb512, .orange, daysAgo: 3),
            make("355190204867956", .iPhone17ProMax, .notInstalled, .tb1, .silver, daysAgo: 5),
            make("353621718999143", .iPhone17Air, .notInstalled, .gb256, .spaceBlack, daysAgo: 8),
            make("358419944925460", .iPhone17ProMax, .blacklisted, .gb512, .blue,
                 blacklist: .blacklisted, remark: "Do Not Use !", daysAgo: 11),
            make("352355705539874", .iPadProM5, .notInstalled, .tb2, .spaceBlack,
                 blacklist: .unknown, remark: "Verizon issue", daysAgo: 14),
            make("352355700833256", .iPadProM5, .inProgress, .tb2, .spaceBlack, country: "UK", daysAgo: 17),
            make("35235570060728", .iPadProM5, .notInstalled, .tb1, .spaceBlack, daysAgo: 20),
            make("351046976044543", .iPhone17ProMax, .claimedVerizon, .gb512, .silver,
                 lock: .locked, carrier: "AT&T", remark: "Ready", daysAgo: 23),
            make("355402754133816", .iPhone17Pro, .notInstalled, .tb1, .orange, country: "China", daysAgo: 26),
            make("358112931481684", .iPadPro11M5, .claimedATT, .tb2, .silver, daysAgo: 29),
            make("356364248084311", .iPhone17ProMax, .installed, .tb1, .silver, country: "", daysAgo: 33),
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

        func field(_ row: [String], _ name: String) -> String {
            guard let position = columns[name], position < row.count else { return "" }
            return row[position].trimmed
        }

        let body = rows.dropFirst().filter { !field($0, "imei").isEmpty }
        let now = Date()

        return body.enumerated().map { offset, row in
            let notes = [field(row, "remark"), field(row, "installed")]
                .filter { !$0.isEmpty }
                .joined(separator: " · ")
            let country = field(row, "country")

            return Device(
                imei: IMEI.normalize(field(row, "imei")),
                model: .parse(field(row, "model")),
                activation: .parse(field(row, "activation status")),
                blacklist: .parse(field(row, "blacklist")),
                storage: .parse(field(row, "storage")),
                color: .parse(field(row, "color")),
                country: country.isEmpty ? "Unknown" : country,
                isUsed: field(row, "used").lowercased() == "yes",
                lock: .parse(field(row, "locked")),
                status: .parse(field(row, "status")),
                carrier: field(row, "carrier"),
                remark: notes,
                // Spread across the recent past so "newest first" has a shape;
                // sheet order stands in for recency.
                dateAdded: now.addingTimeInterval(-Double(body.count - offset) * 1.25 * 86_400)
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
