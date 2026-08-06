//
//  Phone.swift
//  myDeviceRecords
//
//  Phone number and ICCID normalization, mirroring app/services/phone.py.
//
//  The source sheets write the same line a dozen ways — 972-520-4786,
//  9038159708, +1 (214) 656-0281. Two records holding the same line have to
//  compare equal, or a genuine double-assignment hides behind the formatting.
//

import Foundation

nonisolated enum Phone {

    /// Digits only, with a leading US country code dropped.
    ///
    /// `+1 214-656-0281` and `2146560281` are the same line; storing them
    /// differently would split one collision into two innocent-looking rows.
    static func normalize(_ raw: String) -> String {
        let digits = raw.filter(\.isNumber)
        if digits.count == 11, digits.hasPrefix("1") {
            return String(digits.dropFirst())
        }
        return digits
    }

    /// `214-656-0281` for a 10-digit US number, otherwise the digits as-is.
    static func formatDisplay(_ raw: String) -> String {
        let digits = normalize(raw)
        guard digits.count == 10 else { return digits }
        let characters = Array(digits)
        return "\(String(characters[0..<3]))-\(String(characters[3..<6]))-\(String(characters[6...]))"
    }

    /// ICCIDs are 19–20 digits; some sheets pad them with spaces or dashes.
    static func normalizeICCID(_ raw: String) -> String {
        raw.filter(\.isNumber)
    }

    /// ICCIDs are read aloud in 4-digit blocks.
    static func formatICCID(_ raw: String) -> String {
        let digits = normalizeICCID(raw)
        guard digits.count >= 8 else { return digits }
        return stride(from: 0, to: digits.count, by: 4)
            .map { offset in
                let start = digits.index(digits.startIndex, offsetBy: offset)
                let end = digits.index(start, offsetBy: min(4, digits.count - offset))
                return String(digits[start..<end])
            }
            .joined(separator: " ")
    }
}
