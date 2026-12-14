//
//  AppVersion.swift
//  myDeviceRecords
//
//  Which build this is. Both numbers come from the bundle, which Xcode Cloud
//  stamps through ci_scripts/ci_pre_xcodebuild.sh: 1.2 shipping as build 57 is
//  version 1.2.57 (57). Shown on the Account screen, and sent with every
//  request so the API can tell an admin which builds are in use.
//

import Foundation

nonisolated enum AppVersion {

    /// `1.2.57` — the marketing version, with the CI build as its patch.
    static var marketing: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// `57` — unique per uploaded binary.
    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    static var platform: String {
        #if os(macOS)
        "macos"
        #else
        "ios"
        #endif
    }

    /// `1.2.57 (57)`.
    static var label: String { "\(marketing) (\(build))" }

    /// `ios/1.2.57 (57)`, sent as `X-Client-Version`.
    static var clientHeader: String { "\(platform)/\(label)" }

    /// `1.2` from `1.2.57` — release notes are written per major.minor, since
    /// the patch is whatever build number Xcode Cloud reached.
    static func releaseLine(of version: String) -> String {
        version.split(separator: ".").prefix(2).joined(separator: ".")
    }
}
