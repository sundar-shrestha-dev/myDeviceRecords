//
//  Carrier.swift
//  myDeviceRecords
//
//  The three carriers whose BYOD tools this app can read, and how each one is
//  reached.
//
//  All three publish a free "will this phone work on our network" page, and all
//  three refuse a plain HTTP request — but not for the same reason, and the
//  difference decides how each is offered:
//
//    T-Mobile  wants a proof-of-possession signature over the request body,
//              minted by a key their page never exports. That is a request
//              -signing scheme, not an anti-automation control, so their check
//              runs unattended on the server and comes back in a second.
//
//    AT&T      sits behind Akamai Bot Manager: without the cookies their sensor
//              JavaScript earns, the edge answers 403 before their API is
//              reached.
//
//    Verizon   the same, and its request carries a single-use reCAPTCHA
//              Enterprise token.
//
//  Bot management and CAPTCHA exist to establish that a person is present.
//  Rather than work around them, the last two are offered as an *assisted*
//  check: their real page opens in the app, the person completes it, and the
//  app reads the verdict their page receives. That is somebody using a public
//  tool with a note-taker beside them, and it also happens to be the version
//  that keeps working — a phone in someone's hand is not what bot management
//  is looking for.
//

import Foundation

nonisolated enum Carrier: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case tmobile
    case att
    case verizon

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .tmobile: "T-Mobile"
        case .att: "AT&T"
        case .verizon: "Verizon"
        }
    }

    var shortName: String {
        switch self {
        case .tmobile: "T-Mo"
        case .att: "AT&T"
        case .verizon: "VZW"
        }
    }

    /// Where their check is run.
    var pageURL: URL {
        switch self {
        case .tmobile:
            URL(string: "https://www.t-mobile.com/commerce/bring-your-own-phone")!
        case .att:
            URL(string: "https://www.att.com/buy/byod/identify?devicetype=phone")!
        case .verizon:
            URL(string: "https://www.verizon.com/sales/prepaid/byod/enterDeviceIMEI.html")!
        }
    }

    /// Identifies their check request among everything the page fires.
    var endpointFragment: String {
        switch self {
        case .tmobile: "/self-service-shop/v1/byod-check"
        case .att: "/devices/validateimei"
        case .verizon: "/validate-deviceSimId"
        }
    }

    /// Whether the check can be completed without a person.
    ///
    /// False for the two behind bot management and CAPTCHA. Their sheets open
    /// straight onto the page rather than trying to drive it, and the IMEI is
    /// put on the clipboard so it can be pasted in one action.
    var runsUnattended: Bool { self == .tmobile }

    /// Their IMEI field, when it is stable enough to fill for someone.
    ///
    /// Only T-Mobile's is: it carries a real id and their form is
    /// server-rendered. The other two are single-page apps whose markup has no
    /// dependable hook, and a fill that silently misses is worse than not
    /// offering one — so on those the field is left to the person, and the
    /// number is on the clipboard ready to paste.
    var imeiInputSelector: String? {
        self == .tmobile ? "#field-eSim-imei-search" : nil
    }

    var submitButtonSelector: String? {
        self == .tmobile ? "#eSim-imei-compatibility-check-button" : nil
    }

    /// What the app can promise before the sheet opens.
    var approach: String {
        runsUnattended
            ? "Runs on its own — the answer comes back in a few seconds."
            : "Opens \(displayName)'s page with the IMEI copied. Complete their check and "
              + "the result is picked up automatically."
    }
}

// MARK: - A stored verdict

/// One carrier's last answer about a unit.
///
/// A summary rather than the whole response: what a record needs is the answer
/// and the day it was given, since a check from six months ago is a different
/// fact from one taken this morning. Wire format matches the server's
/// `byod_checks` JSON, keyed by `Carrier.rawValue`.
nonisolated struct CarrierCheckRecord: Codable, Hashable, Sendable {
    var checkedAt: Date?
    var verdict: String = ""
    var blockStatus: String = ""
    var lockStatus: String = ""
    var deviceName: String = ""

    enum CodingKeys: String, CodingKey {
        case checkedAt = "checked_at"
        case verdict
        case blockStatus = "block_status"
        case lockStatus = "lock_status"
        case deviceName = "device_name"
    }

    init(
        checkedAt: Date? = nil,
        verdict: String = "",
        blockStatus: String = "",
        lockStatus: String = "",
        deviceName: String = ""
    ) {
        self.checkedAt = checkedAt
        self.verdict = verdict
        self.blockStatus = blockStatus
        self.lockStatus = lockStatus
        self.deviceName = deviceName
    }

    /// Every field optional: this shape is written by three clients and grows.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        checkedAt = try container.decodeIfPresent(Date.self, forKey: .checkedAt)
        verdict = try container.decodeIfPresent(String.self, forKey: .verdict) ?? ""
        blockStatus = try container.decodeIfPresent(String.self, forKey: .blockStatus) ?? ""
        lockStatus = try container.decodeIfPresent(String.self, forKey: .lockStatus) ?? ""
        deviceName = try container.decodeIfPresent(String.self, forKey: .deviceName) ?? ""
    }

    /// JSON-ready, for `Device.writePayload`.
    var payload: [String: Any] {
        var body: [String: Any] = [
            "verdict": verdict,
            "block_status": blockStatus,
            "lock_status": lockStatus,
            "device_name": deviceName,
        ]
        if let checkedAt {
            body["checked_at"] = ISO8601DateFormatter().string(from: checkedAt)
        }
        return body
    }
}
