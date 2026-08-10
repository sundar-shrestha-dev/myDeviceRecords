//
//  ScanField.swift
//  myDeviceRecords
//
//  Which field a scan is filling, and how to recognise its value in whatever
//  the camera reads.
//
//  A handset box carries four or five barcodes side by side — IMEI, IMEI2,
//  serial, ICCID, SKU — and nothing in the payload says which is which. So the
//  scanner never accepts "the barcode it saw": it accepts the first payload
//  that has the shape of the field being filled. That is what lets the camera
//  stay pointed at a whole label instead of being lined up on one code, and it
//  is why scanning into the wrong field is close to impossible: an SKU is not
//  15 Luhn-valid digits, and a serial number is not 20 digits starting 89.
//

import Foundation
import Vision

nonisolated enum ScanField: String, Hashable, Sendable, Identifiable {
    case imei
    case imei2
    case iccid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .imei: "Scan IMEI"
        case .imei2: "Scan Second IMEI"
        case .iccid: "Scan ICCID"
        }
    }

    /// What the camera is hunting for, in the words on the label.
    var prompt: String {
        switch self {
        case .imei, .imei2: "Point at the IMEI barcode"
        case .iccid: "Point at the ICCID barcode on the SIM or its carrier"
        }
    }

    var expectation: String {
        switch self {
        case .imei, .imei2: "15 digits, Luhn-checked"
        case .iccid: "19–20 digits, starting 89"
        }
    }

    /// The value this field would take from a scanned payload, or nil when the
    /// payload is some other code on the same label.
    func value(in payload: String) -> String? {
        let digits = payload.filter(\.isNumber)
        switch self {
        case .imei, .imei2: return Self.imei(in: digits)
        case .iccid: return Self.iccid(in: digits)
        }
    }

    // MARK: - Recognition

    /// A 15-digit Luhn-valid run anywhere in the digits.
    ///
    /// Scanned as a window rather than the whole payload because labels wrap
    /// the number in a prefix often enough — `IMEI:35…`, a leading GS1 AI —
    /// that requiring an exact length would reject perfectly good scans.
    private static func imei(in digits: String) -> String? {
        let characters = Array(digits)

        if characters.count >= 15 {
            for start in 0...(characters.count - 15) {
                let candidate = String(characters[start..<(start + 15)])
                if Luhn.isValid(candidate) { return candidate }
            }
            return nil
        }

        // Some labels print the 14-digit body and leave the check digit to be
        // derived. Recomputing it is exact, not a guess.
        if characters.count == 14, let check = Luhn.checkDigit(for: digits) {
            return digits + String(check)
        }

        return nil
    }

    /// A 19- or 20-digit run beginning with the 89 telecom issuer prefix.
    ///
    /// The 20-digit form ends in a Luhn check digit (ITU-T E.118) and the
    /// 19-digit form doesn't, so a checksummed 20 is preferred — that is what
    /// decides the length when the payload carries trailing digits.
    private static func iccid(in digits: String) -> String? {
        let characters = Array(digits)
        guard characters.count >= 19 else { return nil }

        let starts = (0...(characters.count - 19)).filter {
            characters[$0] == "8" && characters[$0 + 1] == "9"
        }

        for start in starts where start + 20 <= characters.count {
            let candidate = String(characters[start..<(start + 20)])
            if Luhn.isValid(candidate) { return candidate }
        }

        // No checksummed twenty: take what is there. Carriers do issue ICCIDs
        // that don't checksum, and refusing those would make the scanner
        // useless on exactly the SIMs someone is holding.
        for start in starts {
            let available = characters.count - start
            if available >= 20 { return String(characters[start..<(start + 20)]) }
            if available == 19 { return String(characters[start..<(start + 19)]) }
        }

        return nil
    }
}

// MARK: - Symbologies

/// The codes worth looking for on a handset box or a SIM carrier.
///
/// Narrowed rather than left to "everything Vision knows": each extra
/// symbology is another decoder run per frame, and the ones left out (postal
/// codes, GS1 databar variants) don't appear on this kind of label.
nonisolated enum ScanSymbology {
    static let supported: [VNBarcodeSymbology] = [
        .code128,   // the overwhelming majority of IMEI and ICCID labels
        .code39,
        .code93,
        .i2of5,
        .itf14,
        .dataMatrix,
        .qr,
        .pdf417,
        .aztec,
        .codabar,
        .ean13,
        .upce,
    ]
}
