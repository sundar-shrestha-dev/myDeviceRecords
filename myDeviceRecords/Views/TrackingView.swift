//
//  TrackingView.swift
//  myDeviceRecords
//
//  The tracking board: units somebody moved onto it, grouped by who is
//  carrying them.
//
//  A separate screen rather than a filter of the inventory. A unit gets here by
//  being tracked from any row in the app and stays until somebody takes it off;
//  moving one on changes nothing else about it — not its status, not its
//  holder, not its claim. That independence is the point, because the units
//  worth watching are spread across every status the pipeline has.
//
//  Holder is the grouping because the question the board answers is which
//  IMEIs and which lines one person is accountable for.
//

import SwiftUI

struct TrackingView: View {
    @Environment(InventoryStore.self) private var store

    /// The board as it is now, or everything that has come off it.
    enum Mode: String, CaseIterable, Identifiable {
        case board, history
        var id: String { rawValue }
        var displayName: String { self == .board ? "On the Board" : "Previously Tracked" }
    }

    /// Where a tracked unit has got to — the same tabs as the web board. They
    /// filter rather than partition: a unit installed *and* paid shows under
    /// both, and Open is what none of them covers.
    enum Stage: String, CaseIterable, Identifiable {
        case all, open, installed, claimed, paid
        var id: String { rawValue }
        var displayName: String {
            switch self {
            case .all: "All"
            case .open: "Open"
            case .installed: "Installed"
            case .claimed: "Claimed"
            case .paid: "Paid"
            }
        }
        var symbol: String {
            switch self {
            case .all: "square.stack"
            case .open: "circle.dashed"
            case .installed: "checkmark.circle"
            case .claimed: "flag"
            case .paid: "checkmark.seal"
            }
        }

        func includes(_ device: Device) -> Bool {
            let installed = device.status == .installed
            let claimed = device.status.isClaimed || device.rewardState == .claimed
            switch self {
            case .all: return true
            case .installed: return installed
            case .claimed: return claimed
            case .paid: return device.isPaid
            case .open: return !installed && !claimed && !device.isPaid
            }
        }
    }

    @State private var mode: Mode = .board
    @State private var stage: Stage = .all
    @State private var search = ""
    @State private var order: TrackingGroup.Order = .recent
    /// Units queued for the note sheet: one from a row, or a whole group.
    @State private var noteTargets: [Device] = []

    private var tracked: [Device] { store.index.trackedDevices }
    private var staged: [Device] { stage == .all ? tracked : tracked.filter(stage.includes) }

    /// The board, searched then grouped. Searching before grouping is what
    /// makes a hit collapse its group away rather than leaving an empty card.
    private var groups: [TrackingGroup] {
        let needle = search.trimmed.lowercased()
        guard !needle.isEmpty else {
            return TrackingGroup.build(from: staged, order: order)
        }
        // Digits typed with separators still have to find the line and the SIM,
        // and a line typed with its +1 is the same line without it.
        let bare = Phone.normalize(needle)
        let matched = staged.filter { device in
            let haystack = [
                device.imei, device.formattedIMEI, device.imei2, device.serialNumber,
                device.phoneNumber, device.formattedPhoneNumber,
                device.iccid, device.formattedICCID,
                device.assignedTo, device.trackingNote, device.trackedBy,
                device.model.displayName,
            ].joined(separator: " ").lowercased()
            return haystack.contains(needle) || (!bare.isEmpty && haystack.contains(bare))
        }
        return TrackingGroup.build(from: matched, order: order)
    }

    var body: some View {
        NavigationStack {
            Group {
                switch mode {
                case .board: board
                case .history: TrackingHistoryList()
                }
            }
            .ambientBackground()
            .navigationTitle(mode == .board ? "Tracking" : "Previously Tracked")
            .inlineNavigationTitle()
            .navigationDestination(for: Device.self) { DeviceDetailView(device: $0) }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("View", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                }
            }
            .sheet(isPresented: .init(
                get: { !noteTargets.isEmpty },
                set: { if !$0 { noteTargets = [] } }
            )) {
                TrackingNoteSheet(devices: noteTargets) { noteTargets = [] }
                    .mediumSheet()
            }
        }
    }

    // MARK: - Board

    private var board: some View {
            List {
                Section {
                    SyncBanner()
                        .listRowInsets(.init(top: 4, leading: 16, bottom: 4, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    if !tracked.isEmpty {
                        summary
                            .listRowInsets(.init(top: 2, leading: 16, bottom: 6, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }

                if tracked.isEmpty {
                    Section {
                        emptyBoard
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                } else if groups.isEmpty {
                    Section {
                        EmptyStateView(
                            title: "Nothing matches",
                            message: stage == .all
                                ? "No tracked unit matched that search."
                                : "No \(stage.displayName.lowercased()) unit on the board matches.",
                            symbol: "magnifyingglass",
                            actionTitle: stage == .all ? "Clear Search" : "Show All",
                            action: { search = ""; stage = .all }
                        )
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                } else {
                    ForEach(groups) { group in
                        Section {
                            ForEach(group.devices) { device in
                                row(device, in: group)
                            }
                        } header: {
                            header(for: group)
                        }
                    }
                }
            }
            .groupedListStyle()
            .refreshable { await store.refresh() }
            .scrollContentBackground(.hidden)
            .animation(.snappy(duration: 0.28), value: groups.map(\.id))
            .inventorySearchable(text: $search, prompt: "IMEI, line, SIM, holder, note")
            .toolbar {
                ToolbarItem(placement: .barTrailing) {
                    Menu {
                        Picker("Show", selection: $stage) {
                            ForEach(Stage.allCases) { option in
                                Label(
                                    "\(option.displayName) (\(tracked.filter(option.includes).count))",
                                    systemImage: option.symbol
                                )
                                .tag(option)
                            }
                        }
                        Divider()
                        Picker("Order", selection: $order) {
                            ForEach(TrackingGroup.Order.allCases) { option in
                                Label(option.displayName, systemImage: option.symbol)
                                    .tag(option)
                            }
                        }
                    } label: {
                        Label(
                            "Show and Order",
                            systemImage: stage == .all
                                ? "line.3.horizontal.decrease.circle"
                                : "line.3.horizontal.decrease.circle.fill"
                        )
                    }
                    .disabled(tracked.isEmpty)
                }
            }
    }

    // MARK: - Summary

    /// Four numbers, because they are the ones asked in order: how much is on
    /// the board, over how many people, how many lines that really is, and how
    /// much of it is still to pay.
    private var summary: some View {
        let index = store.index
        return HStack(spacing: 10) {
            summaryTile(
                "\(index.trackedCount)", "On the board", symbol: "pin.fill", tint: Theme.accent
            )
            summaryTile(
                "\(TrackingGroup.build(from: tracked).count)",
                "Holders", symbol: "person.2.fill", tint: .purple
            )
            summaryTile(
                "\(index.trackedLineCount)", "Lines", symbol: "phone.fill", tint: .teal
            )
            summaryTile(
                "\(index.trackedPaidCount)/\(index.trackedCount)",
                "Paid", symbol: "checkmark.seal.fill", tint: .green
            )
        }
    }

    private func summaryTile(
        _ value: String, _ label: String, symbol: String, tint: Color
    ) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(tint)
            Text(value)
                .font(.headline)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .cardSurface(padding: 10)
    }

    private var emptyBoard: some View {
        EmptyStateView(
            title: "The board is empty",
            message: """
                Press and hold any device in Inventory and choose Track to watch its IMEI \
                and its line here. Units stay until you take them off — tracking one changes \
                nothing else about it.
                """,
            symbol: "pin.slash"
        )
    }

    // MARK: - Group header

    /// The header carries the group's actions as well as its counts: a bill
    /// covers a person's whole group, so that is the level the action is
    /// usually wanted at, and reaching it through one arbitrary row would act
    /// on the wrong thing.
    private func header(for group: TrackingGroup) -> some View {
        HStack(spacing: 8) {
            Image(systemName: group.isUnassigned ? "person.slash.fill" : "person.fill")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(
                    Theme.gradient(group.isUnassigned ? .gray : Theme.accent),
                    in: .rect(cornerRadius: 6, style: .continuous)
                )

            VStack(alignment: .leading, spacing: 1) {
                Text(group.holder).font(.subheadline.weight(.semibold))
                Text(subtitle(for: group))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 8)

            if !group.withLine.isEmpty {
                Badge(
                    text: "\(group.paid.count)/\(group.withLine.count) paid",
                    symbol: "checkmark.seal.fill",
                    tint: group.isSettled ? .green : .secondary
                )
            }

            Menu {
                groupActions(group)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.body)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .textCase(nil)
        .padding(.vertical, 2)
        .contextMenu { groupActions(group) }
    }

    private func subtitle(for group: TrackingGroup) -> String {
        var parts = ["\(group.count) unit\(group.count == 1 ? "" : "s")"]
        if !group.withLine.isEmpty {
            let lines = group.distinctLines
            parts.append("\(lines) line\(lines == 1 ? "" : "s")")
        }
        if let latest = group.latestTrackedAt {
            parts.append(latest.formatted(.relative(presentation: .numeric)))
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func groupActions(_ group: TrackingGroup) -> some View {
        // Only the unsettled ones: re-paying what is already marked would move
        // those timestamps for no reason.
        Button("Mark \(group.unpaid.count) Paid", systemImage: "checkmark.seal") {
            Task { await store.setPaid(group.unpaid, paid: true) }
        }
        .disabled(group.unpaid.isEmpty)

        Button("Clear Paid on All", systemImage: "seal") {
            Task { await store.setPaid(group.devices, paid: false) }
        }
        .disabled(group.paid.isEmpty)

        Divider()

        Button("Edit Note for Group…", systemImage: "square.and.pencil") {
            noteTargets = group.devices
        }

        Divider()

        Button("Untrack All", systemImage: "pin.slash", role: .destructive) {
            Task { await store.setTracked(group.devices, tracked: false) }
        }
    }

    // MARK: - Row

    private func row(_ device: Device, in group: TrackingGroup) -> some View {
        NavigationLink(value: device) {
            TrackedDeviceRow(device: device, issues: store.issues(for: device))
        }
        .listRowBackground(Color.secondaryGroupedBackground)
        .iosSwipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                Task { await store.setTracked([device], tracked: false) }
            } label: {
                Label("Untrack", systemImage: "pin.slash")
            }
        }
        .iosSwipeActions(edge: .leading) {
            // Settling the line is the one-swipe move on this screen, the way
            // advancing the pipeline is on the inventory list.
            Button {
                Task { await store.setPaid([device], paid: !device.isPaid) }
            } label: {
                Label(
                    device.isPaid ? "Clear Paid" : "Paid",
                    systemImage: device.isPaid ? "seal" : "checkmark.seal"
                )
            }
            .tint(device.isPaid ? .gray : .green)
        }
        .contextMenu {
            DeviceTrackingActions(device: device, group: group.devices) {
                noteTargets = [device]
            }
        }
    }
}

// MARK: - Row content

/// A wider row than the inventory's: this screen exists to show the IMEI, the
/// line, the SIM and the reason side by side, which is exactly what a list row
/// usually has to drop.
struct TrackedDeviceRow: View {
    let device: Device
    var issues: [DeviceIssue] = []

    var body: some View {
        HStack(spacing: 12) {
            DeviceGlyph(device: device, size: 38)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(device.model.displayName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if device.storage != .unknown {
                        Text(device.storage.displayName)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    if device.isPrimary {
                        Image(systemName: "star.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(.yellow)
                    }
                    if let worst = issues.max(by: { $0.severity < $1.severity }) {
                        Image(systemName: worst.symbol)
                            .font(.caption2)
                            .foregroundStyle(worst.tint)
                    }
                }

                Text(device.formattedIMEI)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                if device.hasLine {
                    Label(device.formattedPhoneNumber, systemImage: "phone.fill")
                        .font(.system(.caption2, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                // The SIM sits with the number rather than in a slot of its
                // own: it is the same fact — which line this unit carries — and
                // it is only recorded on some of them.
                if device.hasSIM {
                    Label(device.formattedICCID, systemImage: "simcard.fill")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }

                if !device.trackingNote.isEmpty {
                    Text(device.trackingNote)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                HStack(spacing: 5) {
                    Badge(
                        text: device.status.shortName,
                        symbol: device.status.symbol,
                        tint: device.status.tint,
                        filled: true
                    )
                    // Paid is stated only when it is true. An "Unpaid" badge on
                    // every row would put a warning colour across the whole
                    // board and say nothing — most lines are unpaid most of the
                    // month.
                    if device.isPaid {
                        Badge(text: "Paid", symbol: "checkmark.seal.fill", tint: .green)
                    }
                }
            }

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: 3) {
                if let trackedAt = device.trackedAt {
                    Text(trackedAt.formatted(.relative(presentation: .numeric)))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                if !device.trackedBy.isEmpty {
                    Text(device.trackedBy)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 6)
        .contentShape(.rect)
    }
}

// MARK: - Shared actions

/// The tracking and billing items shared by every context menu in the app, so
/// a row behaves the same wherever it is shown.
struct DeviceTrackingActions: View {
    @Environment(InventoryStore.self) private var store

    let device: Device
    /// The set to act on when the user means the whole group rather than one
    /// row — empty when there isn't one.
    var group: [Device] = []
    var editNote: (() -> Void)?

    var body: some View {
        if device.isTracked {
            Button("Stop Tracking", systemImage: "pin.slash") {
                Task { await store.setTracked([device], tracked: false) }
            }
            if let editNote {
                Button("Edit Tracking Note…", systemImage: "square.and.pencil", action: editNote)
            }
        } else {
            Button("Track This Unit", systemImage: "pin") {
                Task { await store.setTracked([device], tracked: true) }
            }
            if let editNote {
                Button("Track with a Note…", systemImage: "square.and.pencil", action: editNote)
            }
        }

        Divider()

        // Paid is about the line, not the handset, so it is offered whether or
        // not the unit is on the board — but a unit with no line has no bill.
        if device.isPaid {
            Button("Clear Paid", systemImage: "seal") {
                Task { await store.setPaid([device], paid: false) }
            }
        } else {
            Button("Mark Line Paid", systemImage: "checkmark.seal") {
                Task { await store.setPaid([device], paid: true) }
            }
            .disabled(!device.hasLine)
        }
    }
}

#Preview {
    TrackingView()
        .environment(InventoryStore.preview())
        .environment(AuthStore())
}
