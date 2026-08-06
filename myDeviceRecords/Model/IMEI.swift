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

        var sum = 0
        for (index, character) in digits.reversed().enumerated() {
            var value = character.wholeNumberValue ?? 0
            if index % 2 == 1 {
                value *= 2
                if value > 9 { value -= 9 }
            }
            sum += value
        }
        return sum % 10 == 0 ? .valid : .failsChecksum
    }

    static func isValid(_ raw: String) -> Bool { validate(raw).isValid }
}
