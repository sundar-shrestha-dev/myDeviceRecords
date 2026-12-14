//
//  ReleaseNote.swift
//  myDeviceRecords
//
//  What changed in each version, newest first. The app's own notes live here;
//  the API's are fetched from GET /v1/releases in the same shape. Shown to
//  admins under Account → Releases.
//
//  Add an entry in the same commit that runs `Tools/bump-version.sh
//  --bump-minor`. A test fails if the newest entry isn't the release line in
//  the project's MARKETING_VERSION.
//

import SwiftUI

nonisolated struct ReleaseNote: Codable, Hashable, Identifiable, Sendable {
    nonisolated struct Change: Codable, Hashable, Sendable {
        enum Kind: String, Codable, Sendable {
            case added, changed, fixed
        }
        let kind: Kind
        let text: String
    }

    let version: String
    /// `2026-12-14`. Kept as text: a bare date has no time zone to convert.
    let date: String
    let title: String
    let changes: [Change]

    var id: String { version }

    /// The date for display, read as a calendar day rather than UTC midnight —
    /// which would show as the day before anywhere west of Greenwich.
    var displayDate: String {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let day = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return date }
        return day.formatted(date: .abbreviated, time: .omitted)
    }
}

extension ReleaseNote.Change.Kind {
    var label: String {
        switch self {
        case .added: "New"
        case .changed: "Changed"
        case .fixed: "Fixed"
        }
    }

    var tint: Color {
        switch self {
        case .added: .green
        case .changed: .blue
        case .fixed: .orange
        }
    }
}

extension ReleaseNote {
    private static func added(_ text: String) -> Change { Change(kind: .added, text: text) }
    private static func changed(_ text: String) -> Change { Change(kind: .changed, text: text) }
    private static func fixed(_ text: String) -> Change { Change(kind: .fixed, text: text) }

    /// This app's notes, newest first. Versions are the release line (`1.2`);
    /// every build on that line (`1.2.57`) carries the same notes.
    static let app: [ReleaseNote] = [
        ReleaseNote(
            version: "1.3",
            date: "2026-12-14",
            title: "Shared device models and inventory photos",
            changes: [
                added("Admins can add a manufacturer and model name to the shared Device Models catalog. This adds a model option in both clients, not a new inventory record."),
                added("The add and edit pickers include shared models. Custom model names appear on device records and in inventory search."),
                added("iPhone 18 Pro and Pro Max share one inventory photo per exact finish: Black, Silver, Glacier and Burgundy."),
                added("Inventory photos cover Galaxy S26 Ultra, S25 Ultra, Z Fold5 and Z Fold6. Samsung photos can be shared across colors for the same model."),
                changed("Older generic Galaxy Z Fold records keep their icon until identified as Fold5 or Fold6. Devices without matching photos also keep their existing icons."),
                added("Device photo credits link to the original images and reuse licenses."),
            ],
        ),
        ReleaseNote(
            version: "1.2",
            date: "2026-12-14",
            title: "Search by ICCID and phone number, versions and releases",
            changes: [
                added("Search the inventory by ICCID: type or paste it as printed on the SIM carrier, in blocks of four or dashed, or scope it with iccid:."),
                added("Scan an ICCID or IMEI straight into the inventory search with the barcode button."),
                added("Search by phone number however it is written — (972) 520-4786, +1 972 520 4786, 972.520 — or scope it with phone:."),
                added("Account shows this app's version and build next to the API's."),
                added("Account → Releases (admins) lists what changed in the app and the API, and which builds are in use."),
                fixed("Tracking board search finds a line typed with its +1."),
            ]
        ),
        ReleaseNote(
            version: "1.1",
            date: "2026-11-30",
            title: "IMEI checks, tracking history and Samsung lineup",
            changes: [
                added("IMEI checks by IMEI, serial, phone number or ICCID, with reports and history filters."),
                added("Tracking history and board filters, with payment records for each line."),
                added("iPhone 18 catalog and the Samsung Galaxy lineup."),
                added("Incremental sync, trash, per-unit history, bulk actions, saved views and a billing-cycles card."),
                added("T-Mobile and multi-carrier BYOD checks, and a barcode scanner for IMEI and ICCID."),
                added("Non-Apple stock, line tracking, reward claims and the mark-used workflow."),
                changed("Adaptive layouts for iPad and Mac."),
            ]
        ),
        ReleaseNote(
            version: "1.0",
            date: "2026-08-03",
            title: "First release",
            changes: [
                added("Device Records for iOS and macOS: inventory, search, filters and export."),
            ]
        ),
    ]
}
