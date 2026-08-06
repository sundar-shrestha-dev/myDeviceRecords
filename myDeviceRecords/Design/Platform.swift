//
//  Platform.swift
//  myDeviceRecords
//
//  One app target builds for both iOS and macOS. A handful of SwiftUI and
//  UIKit APIs the app relies on are iPhone-only, so they're funnelled through
//  the shims here rather than sprinkling `#if os(iOS)` through every view.
//
//  The rule: on macOS a shim either maps to the AppKit equivalent, or degrades
//  to a no-op that leaves the platform's own default behaviour in place.
//

import SwiftUI

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// MARK: - Pasteboard

enum Pasteboard {
    static func copy(_ text: String) {
        #if os(iOS)
        UIPasteboard.general.string = text
        #elseif os(macOS)
        // AppKit requires an explicit clear before write; without it the new
        // value is appended to the existing pasteboard contents.
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}

// MARK: - System colours

extension Color {
    /// Background behind grouped content.
    static var groupedBackground: Color {
        #if os(iOS)
        Color(.systemGroupedBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }

    /// Fill for a grouped row or card sitting on `groupedBackground`.
    static var secondaryGroupedBackground: Color {
        #if os(iOS)
        Color(.secondarySystemGroupedBackground)
        #else
        Color(nsColor: .controlBackgroundColor)
        #endif
    }
}

// MARK: - Toolbar placement

extension ToolbarItemPlacement {
    /// Leading edge of the navigation bar on iOS, of the window toolbar on macOS.
    static var barLeading: ToolbarItemPlacement {
        #if os(iOS)
        .topBarLeading
        #else
        .navigation
        #endif
    }

    /// Trailing edge.
    static var barTrailing: ToolbarItemPlacement {
        #if os(iOS)
        .topBarTrailing
        #else
        .primaryAction
        #endif
    }
}

// MARK: - View shims

extension View {
    /// Compact inline navigation title. macOS has no such concept.
    @ViewBuilder
    func inlineNavigationTitle() -> some View {
        #if os(iOS)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    /// The grouped list appearance used throughout the app.
    @ViewBuilder
    func groupedListStyle() -> some View {
        #if os(iOS)
        listStyle(.insetGrouped)
        #else
        listStyle(.inset)
        #endif
    }

    /// Search field pinned below the title on iOS; macOS places it in the toolbar.
    @ViewBuilder
    func inventorySearchable(text: Binding<String>, prompt: String) -> some View {
        #if os(iOS)
        searchable(
            text: text,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: prompt
        )
        #else
        searchable(text: text, prompt: prompt)
        #endif
    }

    /// Half-height sheet on iPhone; macOS sheets are always a fixed panel.
    @ViewBuilder
    func mediumSheet() -> some View {
        #if os(iOS)
        presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        #else
        frame(minWidth: 480, minHeight: 560)
        #endif
    }

    /// Sizes a sheet on macOS only; on iOS sheets fill the screen.
    @ViewBuilder
    func macSheetFrame(minWidth: CGFloat = 520, minHeight: CGFloat = 620) -> some View {
        #if os(macOS)
        frame(minWidth: minWidth, minHeight: minHeight)
        #else
        self
        #endif
    }

    /// Numeric keypad for IMEI entry. No hardware keyboard equivalent on macOS.
    @ViewBuilder
    func numericKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.numberPad)
        #else
        self
        #endif
    }

    /// Phone pad for line entry. Distinct from `numericKeyboard` so the field
    /// still accepts the separators people naturally type; they are stripped
    /// on the way into the record.
    @ViewBuilder
    func phoneKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.phonePad)
        #else
        self
        #endif
    }

    @ViewBuilder
    func urlKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.URL)
        #else
        self
        #endif
    }

    /// Suppresses autocapitalization for identifiers and credentials.
    /// macOS text fields don't autocapitalize, so this is a no-op there.
    @ViewBuilder
    func noAutocapitalization() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.never)
        #else
        self
        #endif
    }

    @ViewBuilder
    func uppercaseInput() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.characters)
        #else
        self
        #endif
    }

    /// Dismisses the keyboard when a scroll begins — iOS only.
    @ViewBuilder
    func dismissKeyboardOnScroll() -> some View {
        #if os(iOS)
        scrollDismissesKeyboard(.interactively)
        #else
        self
        #endif
    }

    /// Row swipe actions exist on iOS lists only; macOS gets the context menu,
    /// which every affected row already provides.
    @ViewBuilder
    func iosSwipeActions<T: View>(
        edge: HorizontalEdge,
        allowsFullSwipe: Bool = true,
        @ViewBuilder content: () -> T
    ) -> some View {
        #if os(iOS)
        swipeActions(edge: edge, allowsFullSwipe: allowsFullSwipe, content: content)
        #else
        self
        #endif
    }
}

// MARK: - Window sizing

extension Scene {
    /// A sensible default window size and a resizable window on macOS.
    func platformWindowSizing() -> some Scene {
        #if os(macOS)
        defaultSize(width: 1100, height: 760)
            .windowResizability(.contentMinSize)
        #else
        self
        #endif
    }
}
