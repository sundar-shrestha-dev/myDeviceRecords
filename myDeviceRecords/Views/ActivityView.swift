//
//  ActivityView.swift
//  myDeviceRecords
//
//  Who changed what, across the whole inventory. The Account sheet already
//  shows sign-ins; this is the other half of the audit trail.
//

import SwiftUI

struct ActivityView: View {
    @Environment(InventoryStore.self) private var store

    @State private var events: [DeviceEvent] = []
    @State private var total = 0
    @State private var kinds: Set<DeviceEvent.Kind> = []
    @State private var isLoading = false
    @State private var error: String?

    private static let pageSize = 100

    private var filterableKinds: [DeviceEvent.Kind] {
        [.created, .updated, .statusChanged, .rewardChanged, .deleted, .restored, .imported]
    }

    var body: some View {
        List {
            Section {
                kindChips
                    .listRowInsets(.init(top: 4, leading: 16, bottom: 6, trailing: 16))
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }

            if let error {
                Section {
                    Label(error, systemImage: "wifi.exclamationmark")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }
            }

            if events.isEmpty, !isLoading {
                Section {
                    EmptyStateView(
                        title: "No activity yet",
                        message: kinds.isEmpty
                            ? "Changes to units will show up here as they happen."
                            : "Nothing matches the selected event types.",
                        symbol: "clock.arrow.circlepath"
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            } else {
                ForEach(groupedByDay, id: \.day) { group in
                    Section {
                        ForEach(group.events) { event in
                            row(event)
                        }
                    } header: {
                        Text(group.day.formatted(date: .complete, time: .omitted))
                            .font(.caption.weight(.semibold))
                            .textCase(nil)
                    }
                }

                if events.count < total {
                    Section {
                        Button {
                            Task { await load(more: true) }
                        } label: {
                            HStack {
                                Spacer()
                                if isLoading { ProgressView() } else { Text("Load \(min(Self.pageSize, total - events.count)) more") }
                                Spacer()
                            }
                        }
                        .listRowBackground(Color.clear)
                    }
                }
            }
        }
        .groupedListStyle()
        .scrollContentBackground(.hidden)
        .ambientBackground()
        .refreshable { await load() }
        .navigationTitle("Activity")
        .inlineNavigationTitle()
        .task { await load() }
        .onChange(of: kinds) { Task { await load() } }
    }

    // MARK: - Rows

    @ViewBuilder
    private func row(_ event: DeviceEvent) -> some View {
        // Jump to the unit when it is still in the inventory; a purged or
        // trashed one has nowhere to go, so the row stays plain.
        if let id = event.deviceID, let device = store.devices.first(where: { $0.id == id }) {
            NavigationLink(value: device) {
                EventRow(event: event, showsIMEI: true)
            }
            .listRowBackground(Color.secondaryGroupedBackground)
        } else {
            EventRow(event: event, showsIMEI: true)
                .listRowBackground(Color.secondaryGroupedBackground)
        }
    }

    private var kindChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(filterableKinds, id: \.self) { kind in
                    let sample = DeviceEvent.sample(kind)
                    FilterChip(
                        label: sample.chipLabel,
                        symbol: sample.symbol,
                        tint: sample.tint,
                        isOn: kinds.contains(kind)
                    ) {
                        withAnimation(.snappy) {
                            if kinds.contains(kind) { kinds.remove(kind) } else { kinds.insert(kind) }
                        }
                    }
                }
            }
            .padding(.horizontal, 2)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - Data

    private struct DayGroup {
        let day: Date
        let events: [DeviceEvent]
    }

    private var groupedByDay: [DayGroup] {
        let calendar = Calendar.current
        var order: [Date] = []
        var buckets: [Date: [DeviceEvent]] = [:]
        for event in events {
            let day = calendar.startOfDay(for: event.createdAt)
            if buckets[day] == nil { order.append(day) }
            buckets[day, default: []].append(event)
        }
        return order.map { DayGroup(day: $0, events: buckets[$0] ?? []) }
    }

    private func load(more: Bool = false) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let page = try await InventoryAPI.activity(
                kinds: Array(kinds),
                limit: Self.pageSize,
                offset: more ? events.count : 0
            )
            events = more ? events + page.items : page.items
            total = page.total
            error = nil
        } catch {
            self.error = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }
}

// MARK: - Chip labels

nonisolated extension DeviceEvent {
    /// A representative event of one kind, for labelling a filter chip
    /// without duplicating the title/symbol/tint tables.
    static func sample(_ kind: Kind) -> DeviceEvent {
        DeviceEvent(
            id: 0, deviceID: nil, imei: "", kind: kind, actorUsername: "",
            changes: [:], detail: "", createdAt: Date()
        )
    }

    var chipLabel: String {
        switch kind {
        case .created: "Added"
        case .updated: "Edited"
        case .statusChanged: "Status"
        case .rewardChanged: "Reward"
        case .deleted: "Trashed"
        case .restored: "Restored"
        case .purged: "Purged"
        case .imported: "Imported"
        case .unknown: "Other"
        }
    }
}
