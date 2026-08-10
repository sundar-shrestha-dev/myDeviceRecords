//
//  IMEI.swift
//  myDeviceRecords
//

import Foundation

nonisolated enum IMEIValidity: Hashable, Sendable {
    case valid
    case wrongLength(Int)
    case failsChecksum
    case empty

    var isValid: Bool { self == .valid }

    var message: String {
        switch self {
        case .valid: "Valid IMEI"
        case .wrongLength(let count): "IMEI must be 15 digits — this one has \(count)"
        case .failsChecksum: "Fails the Luhn checksum — likely a typo"
        case .empty: "Enter a 15-digit IMEI"
        }
    }
}

/// The Luhn checksum, shared by the two identifiers that carry one.
///
/// Its own type because the barcode scanner leans on it for more than
/// validation: given a run of digits off a label it is what tells an IMEI from
/// the serial number, the model code and the SKU printed alongside it.
nonisolated enum Luhn {
    /// Whether a digit string checksums, its last digit being the check digit.
    static func isValid(_ digits: String) -> Bool {
        guard !digits.isEmpty, digits.allSatisfy(\.isNumber) else { return false }
        var sum = 0
        for (index, character) in digits.reversed().enumerated() {
            var value = character.wholeNumberValue ?? 0
            if index % 2 == 1 {
                value *= 2
                if value > 9 { value -= 9 }
            }
            sum += value
        }
        return sum % 10 == 0
    }

    /// The digit that would complete `body` — the check digit it is missing.
    static func checkDigit(for body: String) -> Character? {
        guard !body.isEmpty, body.allSatisfy(\.isNumber) else { return nil }
        var sum = 0
        // The body sits one place left of where it will be once the check
        // digit is appended, so the doubling alternates from the other foot.
        for (index, character) in body.reversed().enumerated() {
            var value = character.wholeNumberValue ?? 0
            if index % 2 == 0 {
                value *= 2
                if value > 9 { value -= 9 }
            }
            sum += value
        }
        return Character(String((10 - sum % 10) % 10))
    }
}

nonisolated enum IMEI {
    /// Keeps only digits, so pasted values with spaces or dashes still work.
    static func normalize(_ raw: String) -> String {
        raw.filter(\.isNumber)
    }

    /// Standard Luhn check — the 15th IMEI digit checksums the first 14.
    static func validate(_ raw: String) -> IMEIValidity {
        let digits = normalize(raw)
        if digits.isEmpty { return .empty }
        guard digits.count == 15 else { return .wrongLength(digits.count) }
        return Luhn.isValid(digits) ? .valid : .failsChecksum
    }

    static func isValid(_ raw: String) -> Bool { validate(raw).isValid }
}
