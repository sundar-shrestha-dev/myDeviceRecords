//
//  TrackingHistoryList.swift
//  myDeviceRecords
//
//  Previously tracked: every unit that has come off the tracking board, one
//  row per spell on it, with the number, ICCID and holder it carried while it
//  was watched and whether that line was paid.
//
//  Read from the server rather than built from the inventory in memory: the
//  line and holder here are the ones from back then, and a purged unit's
//  records outlive the unit. Same data and actions as the web app's
//  "Previously tracked" page.
//

import SwiftUI

struct TrackingHistoryList: View {
    @Environment(InventoryStore.self) private var store

    @State private var paid: TrackingHistoryAPI.PaidFilter = .all
    @State private var withLine = false
    @State private var search = ""
    @State private var page: TrackingHistoryPage?
    @State private var rows: [TrackingStint] = []
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var error: String?

    private static let pageSize = 100

    /// What the list is showing; a change reloads from the first page.
    private struct Filter: Equatable {
        var paid: TrackingHistoryAPI.PaidFilter
        var withLine: Bool
        var search: String
    }

    private var filter: Filter { Filter(paid: paid, withLine: withLine, search: search) }

    var body: some View {
        List {
            Section {
                Picker("Payment", selection: $paid) {
                    ForEach(TrackingHistoryAPI.PaidFilter.allCases) { option in
                        Text(label(for: option)).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(.init(top: 4, leading: 16, bottom: 4, trailing: 16))

                Toggle("Only with a phone number or ICCID", isOn: $withLine)
                    .font(.subheadline)
                    .listRowBackground(Color.secondaryGroupedBackground)
            }

            if let error {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                    Button("Try Again") { Task { await load() } }
                }
            } else if rows.isEmpty && !isLoading {
                Section {
                    EmptyStateView(
                        title: isFiltered ? "Nothing matches" : "Nothing has come off the board yet",
                        message: isFiltered
                            ? "Try a different search, or clear the filters above."
                            : "When a unit is taken off the tracking board it lands here, with the number, ICCID and holder it carried and whether its line was paid.",
                        symbol: "clock.arrow.circlepath"
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            } else {
                Section {
                    ForEach(rows) { stint in
                        row(stint)
                    }
                    if let page, rows.count < page.total {
                        Button {
                            Task { await loadMore() }
                        } label: {
                            HStack {
                                if isLoadingMore { ProgressView().controlSize(.small) }
                                Text("Show More (\(page.total - rows.count) left)")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .disabled(isLoadingMore)
                    }
                } header: {
                    if let page {
                        Text("\(page.total) record\(page.total == 1 ? "" : "s") · \(page.paid) paid · \(page.withLine) with a line")
                            .textCase(nil)
                    }
                }
            }
        }
        .groupedListStyle()
        .scrollContentBackground(.hidden)
        .overlay {
            if isLoading && rows.isEmpty { ProgressView() }
        }
        .refreshable { await load() }
        .inventorySearchable(text: $search, prompt: "IMEI, number, ICCID, holder, note")
        .task(id: filter) {
            // Debounces typing: a newer filter cancels this task while it sleeps.
            if !filter.search.isEmpty {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
            }
            await load()
        }
    }

    private var isFiltered: Bool { paid != .all || withLine || !search.trimmed.isEmpty }

    private func label(for option: TrackingHistoryAPI.PaidFilter) -> String {
        guard let page else { return option.displayName }
        let count = switch option {
        case .all: page.paid + page.unpaid
        case .paid: page.paid
        case .unpaid: page.unpaid
        }
        return "\(option.displayName) \(count)"
    }

    // MARK: - Row

    @ViewBuilder
    private func row(_ stint: TrackingStint) -> some View {
        let device = stint.deviceID.flatMap { id in store.devices.first { $0.id == id } }
        Group {
            if let device {
                NavigationLink(value: device) { StintRow(stint: stint) }
            } else {
                StintRow(stint: stint)
            }
        }
        .listRowBackground(Color.secondaryGroupedBackground)
        .iosSwipeActions(edge: .leading) {
            Button {
                Task { await togglePaid(stint) }
            } label: {
                Label(
                    stint.isPaid ? "Clear Paid" : "Paid",
                    systemImage: stint.isPaid ? "seal" : "checkmark.seal"
                )
            }
            .tint(stint.isPaid ? .gray : .green)
        }
        .iosSwipeActions(edge: .trailing, allowsFullSwipe: false) {
            if let device, !device.isTracked {
                Button {
                    Task { await store.setTracked([device], tracked: true, note: stint.note) }
                } label: {
                    Label("Track Again", systemImage: "pin")
                }
                .tint(Theme.accent)
            }
        }
        .contextMenu {
            Button(
                stint.isPaid ? "Clear Paid" : "Mark Paid",
                systemImage: stint.isPaid ? "seal" : "checkmark.seal"
            ) {
                Task { await togglePaid(stint) }
            }
            if let device, !device.isTracked {
                Button("Track Again", systemImage: "pin") {
                    Task { await store.setTracked([device], tracked: true, note: stint.note) }
                }
            }
            if !stint.imei.isEmpty {
                Button("Copy IMEI", systemImage: "doc.on.doc") { Pasteboard.copy(stint.imei) }
            }
            if !stint.phoneNumber.isEmpty {
                Button("Copy Number", systemImage: "phone") { Pasteboard.copy(stint.phoneNumber) }
            }
            if !stint.iccid.isEmpty {
                Button("Copy ICCID", systemImage: "simcard") { Pasteboard.copy(stint.iccid) }
            }
        }
    }

    // MARK: - Loading

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await TrackingHistoryAPI.history(
                search: search, paid: paid, withLine: withLine, limit: Self.pageSize
            )
            page = result
            rows = result.items
            error = nil
        } catch is CancellationError {
            return
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func loadMore() async {
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let result = try await TrackingHistoryAPI.history(
                search: search, paid: paid, withLine: withLine,
                limit: Self.pageSize, offset: rows.count
            )
            page = result
            rows += result.items
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func togglePaid(_ stint: TrackingStint) async {
        do {
            let updated = try await TrackingHistoryAPI.setPaid(stint, paid: !stint.isPaid)
            if let index = rows.firstIndex(where: { $0.id == updated.id }) {
                rows[index] = updated
            }
            // The tab counts move with it.
            if let fresh = try? await TrackingHistoryAPI.history(
                search: search, paid: paid, withLine: withLine, limit: 1
            ) {
                page = fresh
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Row content

struct StintRow: View {
    let stint: TrackingStint

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(stint.imei.isEmpty ? "No IMEI" : stint.formattedIMEI)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                Spacer(minLength: 6)
                Badge(
                    text: stint.isPaid ? "Paid" : "Not Paid",
                    symbol: stint.isPaid ? "checkmark.seal.fill" : "seal",
                    tint: stint.isPaid ? .green : .secondary
                )
            }

            Text("\(stint.modelName) · \(stint.holder)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)

            HStack(spacing: 12) {
                Label(
                    stint.phoneNumber.isEmpty ? "—" : stint.formattedPhoneNumber,
                    systemImage: "phone.fill"
                )
                Label(stint.iccid.isEmpty ? "—" : stint.formattedICCID, systemImage: "simcard.fill")
                    .lineLimit(1)
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(stint.hasLine ? .primary : .secondary)

            Text(timeline)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            if stint.deviceID == nil {
                Text("Purged from the inventory")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 2)
    }

    private var timeline: String {
        var text = "Tracked \(stint.trackedAt.formatted(date: .abbreviated, time: .omitted))"
        if !stint.trackedBy.isEmpty { text += " by \(stint.trackedBy)" }
        if let released = stint.releasedAt {
            text += " → off \(released.formatted(date: .abbreviated, time: .omitted))"
            if !stint.releasedBy.isEmpty { text += " by \(stint.releasedBy)" }
        }
        if let paidAt = stint.paidAt {
            text += " · paid \(paidAt.formatted(date: .abbreviated, time: .omitted))"
        }
        if !stint.note.isEmpty { text += " · “\(stint.note)”" }
        return text
    }
}
