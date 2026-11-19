//
//  AdaptiveLayout.swift
//  myDeviceRecords
//
//  Layout decisions keyed to the width a screen actually has — measured from
//  its container, never inferred from the device.
//
//  Why not the idiom or UIScreen: iPhone Duo has two displays. Folded, the app
//  runs on the 5.4" cover display (about 466 × 678 pt, compact width, the
//  Dynamic Island down one side). Open, it runs on the 7.6" inner display
//  (about 951 × 669 pt — wider than tall, regular width *and* height) while
//  still reporting the phone idiom, and `UIScreen.main` keeps describing the
//  cover display. An idiom or screen check would lay a 951-point canvas out
//  as a phone. The window a view sits in is the only reliable input, and it
//  also covers iPad split view, Stage Manager and resizable Mac windows.
//
//  Safe areas carry the rest: on the Duo the system bars sit on the trailing
//  edge rather than across the top, so content must stay inside the safe area
//  (only backgrounds ignore it) and never hard-code a top inset.
//

import SwiftUI

/// Width bands. The thresholds are in points of *available* width.
nonisolated enum LayoutWidth: Int, Comparable, Sendable {
    /// Any iPhone in portrait, iPhone Duo folded (cover display).
    case compact
    /// iPhone landscape, iPhone Duo open, iPad portrait, narrow split view.
    case regular
    /// iPad landscape, large Mac windows.
    case expanded

    init(width: CGFloat) {
        switch width {
        case ..<700: self = .compact
        case ..<1100: self = .regular
        default: self = .expanded
        }
    }

    /// Side-by-side columns of cards, where a screen has independent cards.
    var cardColumns: Int { self == .compact ? 1 : 2 }

    /// How wide a scrolling card column may grow before it stops reading as
    /// one column and starts reading as a stretched phone layout.
    var contentMaxWidth: CGFloat {
        switch self {
        case .compact: 720
        case .regular: 1000
        case .expanded: 1240
        }
    }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

extension View {
    /// Keeps `width` in step with this view's own width, so folding or
    /// unfolding an iPhone Duo, rotating, or resizing a window re-lays out.
    func readLayoutWidth(into width: Binding<LayoutWidth>) -> some View {
        onGeometryChange(for: LayoutWidth.self) { proxy in
            LayoutWidth(width: proxy.size.width)
        } action: { newValue in
            width.wrappedValue = newValue
        }
    }
}
