//
//  DeviceIssue.swift
//  myDeviceRecords
//
//  Data-quality flags. Computed from a record, never stored — a record fixed
//  in one place un-flags itself everywhere with no reconciliation step.
//

import SwiftUI

nonisolated enum DeviceIssue: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case blacklisted    = "blacklisted"
    case doNotUse       = "do_not_use"
    case duplicateIMEI  = "duplicate_imei"
    case invalidIMEI    = "invalid_imei"
    case unverified     = "unverified"
    case missingCountry = "missing_country"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .blacklisted: "Blacklisted"
        case .doNotUse: "Flagged Do-Not-Use"
        case .duplicateIMEI: "Duplicate IMEI"
        case .invalidIMEI: "Malformed IMEI"
        case .unverified: "Blacklist Unverified"
        case .missingCountry: "Missing Country"
        }
    }

    var detail: String {
        switch self {
        case .blacklisted: "Reported blacklisted — cannot be activated or sold."
        case .doNotUse: "A remark on this record says do not use."
        case .duplicateIMEI: "This IMEI is recorded on more than one row."
        case .invalidIMEI: "Not 15 digits, or fails the Luhn checksum."
        case .unverified: "Blacklist status was never confirmed."
        case .missingCountry: "No country of origin recorded."
        }
    }

    var symbol: String {
        switch self {
        case .blacklisted: "exclamationmark.octagon.fill"
        case .doNotUse: "hand.raised.fill"
        case .duplicateIMEI: "doc.on.doc.fill"
        case .invalidIMEI: "number.circle.fill"
        case .unverified: "questionmark.circle.fill"
        case .missingCountry: "globe.badge.chevron.backward"
        }
    }

    var tint: Color {
        switch self {
        case .blacklisted, .doNotUse: .red
        case .duplicateIMEI, .invalidIMEI: .orange
        case .unverified: .yellow
        case .missingCountry: .blue
        }
    }

    /// Higher sorts first.
    var severity: Int {
        switch self {
        case .blacklisted: 5
        case .doNotUse: 4
        case .duplicateIMEI: 3
        case .invalidIMEI: 2
        case .unverified: 1
        case .missingCountry: 0
        }
    }

    /// Contribution to the health-score penalty.
    var weight: Double {
        switch self {
        case .blacklisted: 1.0
        case .doNotUse: 0.8
        case .duplicateIMEI: 0.6
        case .invalidIMEI: 0.5
        case .unverified: 0.3
        case .missingCountry: 0.15
        }
    }

    /// Blocks a unit from shipping, as opposed to merely needing attention.
    var isBlocking: Bool { self == .blacklisted || self == .doNotUse }
}
