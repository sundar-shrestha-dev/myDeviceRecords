//
//  Exporter.swift
//  myDeviceRecords
//
//  Turns records into a file. CSV for spreadsheets, JSON for anything that has
//  to read it back programmatically.
//

import Foundation

#if os(macOS)
import AppKit
#endif

enum ExportFormat: String, CaseIterable, Identifiable, Sendable {
    case csv, json

    var id: String { rawValue }
    var displayName: String { self == .csv ? "CSV" : "JSON" }
    var fileExtension: String { rawValue }
    var symbol: String { self == .csv ? "tablecells" : "curlybraces" }

    var detail: String {
        switch self {
        case .csv: "Opens in Numbers, Excel, or Google Sheets."
        case .json: "Preserves every field exactly, for re-import or scripting."
        }
    }
}

enum ExportScope: String, CaseIterable, Identifiable, Sendable {
    case currentView, all, flagged

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .currentView: "Current View"
        case .all: "All Records"
        case .flagged: "Flagged Only"
        }
    }

    var detail: String {
        switch self {
        case .currentView: "Exactly what's on screen — search, filters and sort applied."
        case .all: "Every record, ignoring the current filters."
        case .flagged: "Only records with a data-quality flag."
        }
    }

    var symbol: String {
        switch self {
        case .currentView: "line.3.horizontal.decrease.circle"
        case .all: "tray.full"
        case .flagged: "exclamationmark.triangle"
        }
    }
}

enum Exporter {

    // MARK: Building

    /// Resolves a scope against the store's current state.
    @MainActor
    static func devices(for scope: ExportScope, store: InventoryStore) -> [Device] {
        switch scope {
        case .currentView: store.results.allDevices
        case .all: store.devices
        case .flagged: store.index.flaggedDevices
        }
    }

    static func data(
        _ devices: [Device],
        format: ExportFormat,
        index: InventoryIndex
    ) throws -> Data {
        switch format {
        case .csv: Data(csv(devices, index: index).utf8)
        case .json: try json(devices, index: index)
        }
    }

    static func filename(format: ExportFormat, scope: ExportScope, date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        let suffix = switch scope {
        case .currentView: "view"
        case .all: "all"
        case .flagged: "flagged"
        }
        return "device-records-\(suffix)-\(formatter.string(from: date)).\(format.fileExtension)"
    }

    // MARK: CSV

    private static let csvColumns = [
        "IMEI", "IMEI 2", "Serial", "Make", "Model", "Status", "Capacity", "Finish",
        "Activation", "Blacklist", "SIM Lock", "Condition", "Country", "Carrier",
        "Phone Number", "ICCID", "Assigned To", "Primary",
        "Availability", "Reward State", "Claimed By", "Claim Reference", "Claimed At",
        "Non-US", "Notes", "Issues", "IMEI Valid",
        "Tracked", "Tracking Note", "Tracked By", "Paid", "Paid By", "Date Added",
    ]

    static func csv(_ devices: [Device], index: InventoryIndex) -> String {
        var out = csvColumns.joined(separator: ",") + "\r\n"

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]

        for device in devices {
            let issues = index.issues(for: device).map(\.title).joined(separator: "; ")
            // Explicitly typed: at this width the inference for a bare array
            // literal of mixed ternaries and optionals gets expensive enough
            // for the type-checker to give up on it.
            let fields: [String] = [
                device.imei,
                device.imei2,
                device.serialNumber,
                device.make.displayName,
                device.model.displayName,
                device.status.displayName,
                device.storage.displayName,
                device.color.displayName,
                device.activation.displayName,
                device.blacklist.displayName,
                device.lock.displayName,
                device.isUsed ? "Used" : "New",
                device.displayCountry,
                device.carrier,
                // Formatted rather than raw: a spreadsheet reading a bare
                // 10-digit string as a number drops the leading zero.
                device.formattedPhoneNumber,
                device.iccid,
                device.assignedTo,
                device.isPrimary ? "Yes" : "No",
                device.availability.displayName,
                device.rewardState.displayName,
                device.claimedBy,
                device.claimReference,
                device.claimedAt.map(formatter.string(from:)) ?? "",
                device.isNonUS ? "Yes" : "No",
                device.remark,
                issues,
                IMEI.isValid(device.imei) ? "Yes" : "No",
                device.trackedAt.map(formatter.string(from:)) ?? "",
                device.trackingNote,
                device.trackedBy,
                device.paidAt.map(formatter.string(from:)) ?? "",
                device.paidBy,
                formatter.string(from: device.dateAdded),
            ]
            out += fields.map(escape).joined(separator: ",") + "\r\n"
        }
        return out
    }

    /// RFC-4180 quoting. Without this a note containing a comma silently
    /// shifts every following column by one.
    ///
    /// `nonisolated` so it can be passed as a bare function value to `map`,
    /// whose closure parameter is not main-actor isolated.
    nonisolated private static func escape(_ value: String) -> String {
        guard value.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline }) else {
            return value
        }
        return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    // MARK: JSON

    private struct ExportedDevice: Encodable {
        let imei: String
        let imeiFormatted: String
        let imeiValid: Bool
        let imei2: String
        let serialNumber: String
        let make: String
        let makeName: String
        let model: String
        let modelName: String
        let status: String
        let statusName: String
        let storage: String
        let storageName: String
        let color: String
        let colorName: String
        let activation: String
        let blacklist: String
        let lockState: String
        let condition: String
        let country: String
        let carrier: String
        let phoneNumber: String
        let phoneFormatted: String
        let iccid: String
        let assignedTo: String
        let isPrimary: Bool
        let availability: String
        let availabilityName: String
        let rewardState: String
        let claimedBy: String
        let claimReference: String
        let claimedAt: Date?
        let isNonUS: Bool
        let notes: String
        let issues: [String]
        let isTracked: Bool
        let trackedAt: Date?
        let trackedBy: String
        let trackingNote: String
        let isPaid: Bool
        let paidAt: Date?
        let paidBy: String
        let dateAdded: Date
    }

    private struct ExportEnvelope: Encodable {
        let exportedAt: Date
        let recordCount: Int
        let healthScore: Int
        let devices: [ExportedDevice]
    }

    static func json(_ devices: [Device], index: InventoryIndex) throws -> Data {
        let payload = ExportEnvelope(
            exportedAt: Date(),
            recordCount: devices.count,
            healthScore: index.healthScore,
            devices: devices.map { device in
                ExportedDevice(
                    imei: device.imei,
                    imeiFormatted: device.formattedIMEI,
                    imeiValid: IMEI.isValid(device.imei),
                    imei2: device.imei2,
                    serialNumber: device.serialNumber,
                    make: device.make.rawValue,
                    makeName: device.make.displayName,
                    model: device.model.rawValue,
                    modelName: device.model.displayName,
                    status: device.status.rawValue,
                    statusName: device.status.displayName,
                    storage: device.storage.rawValue,
                    storageName: device.storage.displayName,
                    color: device.color.rawValue,
                    colorName: device.color.displayName,
                    activation: device.activation.rawValue,
                    blacklist: device.blacklist.rawValue,
                    lockState: device.lock.rawValue,
                    condition: device.isUsed ? "used" : "new",
                    country: device.displayCountry,
                    carrier: device.carrier,
                    phoneNumber: device.phoneNumber,
                    phoneFormatted: device.formattedPhoneNumber,
                    iccid: device.iccid,
                    assignedTo: device.assignedTo,
                    isPrimary: device.isPrimary,
                    availability: device.availability.rawValue,
                    availabilityName: device.availability.displayName,
                    rewardState: device.rewardState.rawValue,
                    claimedBy: device.claimedBy,
                    claimReference: device.claimReference,
                    claimedAt: device.claimedAt,
                    isNonUS: device.isNonUS,
                    notes: device.remark,
                    issues: index.issues(for: device).map(\.rawValue),
                    isTracked: device.isTracked,
                    trackedAt: device.trackedAt,
                    trackedBy: device.trackedBy,
                    trackingNote: device.trackingNote,
                    isPaid: device.isPaid,
                    paidAt: device.paidAt,
                    paidBy: device.paidBy,
                    dateAdded: device.dateAdded
                )
            }
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(payload)
    }

    // MARK: Delivery

    /// Writes to a temporary file so the result can be handed to a share sheet
    /// or a save panel by URL.
    static func writeTemporary(_ data: Data, filename: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        try data.write(to: url, options: .atomic)
        return url
    }

    #if os(macOS)
    /// Mac has no share sheet worth using for this — a save panel is what the
    /// user expects, and it lets them choose the destination directly.
    @MainActor
    static func presentSavePanel(data: Data, filename: String) -> Bool {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = filename
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        do {
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            return false
        }
    }
    #endif
}
