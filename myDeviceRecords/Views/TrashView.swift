//
//  TrashView.swift
//  myDeviceRecords
//
//  Units an admin has deleted. Nothing here is gone yet: restore brings a
//  unit back exactly as it was, and only "Delete Permanently" is final.
//

import SwiftUI

struct TrashView: View {
    @Environment(InventoryStore.self) private var store

    @State private var isLoading = false
    @State private var purgeCandidate: Device?
    @State private var confirmingEmpty = false

    var body: some View {
        List {
            if store.trash.isEmpty {
                Section {
                    EmptyStateView(
                        title: isLoading ? "Loading…" : "Trash is empty",
                        message: isLoading
                            ? "Fetching deleted units."
                            : "Deleted units wait here until they are restored or removed for good.",
                        symbol: "trash"
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            } else {
                Section {
                    ForEach(store.trash) { device in
                        row(device)
                    }
                } footer: {
                    Text("\(store.trash.count) unit\(store.trash.count == 1 ? "" : "s"). Restoring puts a unit back exactly as it was, history included.")
                }
            }
        }
        .groupedListStyle()
        .scrollContentBackground(.hidden)
        .ambientBackground()
        .refreshable { await store.loadTrash() }
        .navigationTitle("Recently Deleted")
        .inlineNavigationTitle()
        .toolbar {
            if !store.trash.isEmpty {
                ToolbarItem(placement: .barTrailing) {
                    Button("Empty", role: .destructive) { confirmingEmpty = true }
                }
            }
        }
        .task {
            isLoading = true
            await store.loadTrash()
            isLoading = false
        }
        .confirmationDialog(
            "Delete permanently?",
            isPresented: .init(
                get: { purgeCandidate != nil },
                set: { if !$0 { purgeCandidate = nil } }
            ),
            titleVisibility: .visible,
            presenting: purgeCandidate
        ) { device in
            Button("Delete \(device.shortIMEI) Permanently", role: .destructive) {
                Task { await store.purge(device) }
            }
        } message: { _ in
            Text("This can't be undone. The unit's history stays in the activity log.")
        }
        .confirmationDialog(
            "Empty the trash?",
            isPresented: $confirmingEmpty,
            titleVisibility: .visible
        ) {
            Button("Delete \(store.trash.count) Units Permanently", role: .destructive) {
                Task { await store.emptyTrash() }
            }
        } message: {
            Text("Every unit here is removed for good. Their history stays in the activity log.")
        }
    }

    private func row(_ device: Device) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            DeviceRow(device: device)
            if let deletedAt = device.deletedAt {
                Text("Deleted \(deletedAt.formatted(.relative(presentation: .named)))\(device.deletedBy.isEmpty ? "" : " by @\(device.deletedBy)")")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .listRowBackground(Color.secondaryGroupedBackground)
        .iosSwipeActions(edge: .leading) {
            Button {
                Task { await store.restore(device) }
            } label: {
                Label("Restore", systemImage: "arrow.uturn.backward")
            }
            .tint(.green)
        }
        .iosSwipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) { purgeCandidate = device } label: {
                Label("Delete Permanently", systemImage: "xmark.bin")
            }
        }
        .contextMenu {
            Button("Restore", systemImage: "arrow.uturn.backward") {
                Task { await store.restore(device) }
            }
            Button("Delete Permanently", systemImage: "xmark.bin", role: .destructive) {
                purgeCandidate = device
            }
        }
    }
}
