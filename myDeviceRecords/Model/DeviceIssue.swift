//
//  DeviceIssue.swift
//  myDeviceRecords
//
//  Data-quality flags. Computed from a record, never stored — a record fixed
//  in one place un-flags itself everywhere with no reconciliation step.
//
//  Severities and weights mirror app/enums.py so the health score the app
//  computes offline matches the one the server reports.
//

import SwiftUI

nonisolated enum DeviceIssue: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case blacklisted          = "blacklisted"
    case doNotUse             = "do_not_use"
    case previouslyClaimed    = "previously_claimed"
    case duplicateIMEI        = "duplicate_imei"
    case invalidIMEI          = "invalid_imei"
    case duplicatePhoneNumber = "duplicate_phone_number"
    case unverified           = "unverified"
    case missingSIM           = "missing_sim"
    case missingCountry       = "missing_country"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .blacklisted: "Blacklisted"
        case .doNotUse: "Flagged Do-Not-Use"
        case .previouslyClaimed: "Previously Claimed"
        case .duplicateIMEI: "Duplicate IMEI"
        case .invalidIMEI: "Malformed IMEI"
        case .duplicatePhoneNumber: "Duplicate Line"
        case .unverified: "Blacklist Unverified"
        case .missingSIM: "Missing SIM"
        case .missingCountry: "Missing Country"
        }
    }

    var detail: String {
        switch self {
        case .blacklisted: "Reported blacklisted — cannot be activated or sold."
        case .doNotUse: "A remark on this record says do not use."
        case .previouslyClaimed: "Claimed on a prior account — verify before deploying."
        case .duplicateIMEI: "This IMEI is recorded on more than one row."
        case .invalidIMEI: "Not 15 digits, or fails the Luhn checksum."
        case .duplicatePhoneNumber: "This phone number is assigned to more than one unit."
        case .unverified: "Blacklist status was never confirmed."
        case .missingSIM: "In service but no ICCID recorded for its SIM."
        case .missingCountry: "No country of origin recorded."
        }
    }

    var symbol: String {
        switch self {
        case .blacklisted: "exclamationmark.octagon.fill"
        case .doNotUse: "hand.raised.fill"
        case .previouslyClaimed: "clock.badge.exclamationmark.fill"
        case .duplicateIMEI: "doc.on.doc.fill"
        case .invalidIMEI: "number.circle.fill"
        case .duplicatePhoneNumber: "phone.badge.waveform.fill"
        case .unverified: "questionmark.circle.fill"
        case .missingSIM: "simcard.fill"
        case .missingCountry: "globe.badge.chevron.backward"
        }
    }

    var tint: Color {
        switch self {
        case .blacklisted, .doNotUse: .red
        case .previouslyClaimed: .orange
        case .duplicateIMEI, .invalidIMEI: .orange
        case .duplicatePhoneNumber: .pink
        case .unverified: .yellow
        case .missingSIM: .teal
        case .missingCountry: .blue
        }
    }

    /// Higher sorts first.
    var severity: Int {
        switch self {
        case .blacklisted: 8
        case .doNotUse: 7
        case .previouslyClaimed: 6
        case .duplicateIMEI: 5
        case .invalidIMEI: 4
        case .duplicatePhoneNumber: 3
        case .unverified: 2
        case .missingSIM: 1
        case .missingCountry: 0
        }
    }

    /// Contribution to the health-score penalty.
    var weight: Double {
        switch self {
        case .blacklisted: 1.0
        case .doNotUse: 0.8
        case .previouslyClaimed: 0.7
        case .duplicateIMEI: 0.6
        case .invalidIMEI: 0.5
        case .duplicatePhoneNumber: 0.4
        case .unverified: 0.3
        case .missingSIM: 0.2
        case .missingCountry: 0.15
        }
    }

    /// Blocks a unit from shipping, as opposed to merely needing attention.
    var isBlocking: Bool { self == .blacklisted || self == .doNotUse }
}
