//
//  SavedViewsSheet.swift
//  myDeviceRecords
//
//  Rename, overwrite, or delete saved views. Applying one lives in the
//  toolbar menu, where it is one tap away; this is for the housekeeping.
//

import SwiftUI

struct SavedViewsSheet: View {
    @Environment(InventoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var renaming: SavedView?
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                if store.savedViews.isEmpty {
                    EmptyStateView(
                        title: "No saved views",
                        message: "Set up a search, filters and sort in the inventory, then choose Save Current View from the bookmark menu.",
                        symbol: "bookmark"
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                } else {
                    Section {
                        ForEach(store.savedViews) { view in
                            row(view)
                        }
                    } footer: {
                        Text("Views are stored on your account and follow you between devices.")
                    }
                }
            }
            .groupedListStyle()
            .scrollContentBackground(.hidden)
            .ambientBackground()
            .navigationTitle("Saved Views")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Rename View", isPresented: .init(
                get: { renaming != nil },
                set: { if !$0 { renaming = nil } }
            ), presenting: renaming) { view in
                TextField("Name", text: $newName)
                Button("Rename") {
                    Task { await store.rename(view, to: newName) }
                }
                .disabled(newName.trimmed.isEmpty)
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                EmptyView()
            }
        }
    }

    private func row(_ view: SavedView) -> some View {
        let isCurrent = view.query == store.query
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: isCurrent ? "bookmark.fill" : "bookmark")
                    .foregroundStyle(Theme.accent)
                Text(view.name).font(.subheadline.weight(.semibold))
                Spacer()
                if isCurrent {
                    Text("Current").font(.caption2).foregroundStyle(.secondary)
                }
            }
            let chips = view.query.summaryChips
            Text(chips.isEmpty ? "Everything, \(view.query.sort.directionLabel(ascending: view.query.sortAscending).lowercased())" : chips.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(.vertical, 2)
        .listRowBackground(Color.secondaryGroupedBackground)
        .contentShape(.rect)
        .onTapGesture {
            store.apply(view)
            dismiss()
        }
        .iosSwipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                Task { await store.deleteSavedView(view) }
            } label: {
                Label("Delete", systemImage: "trash")
            }
            Button {
                newName = view.name
                renaming = view
            } label: {
                Label("Rename", systemImage: "pencil")
            }
        }
        .contextMenu {
            Button("Apply", systemImage: "line.3.horizontal.decrease.circle") {
                store.apply(view)
                dismiss()
            }
            Button("Rename…", systemImage: "pencil") {
                newName = view.name
                renaming = view
            }
            Button("Replace with Current Filters", systemImage: "arrow.triangle.2.circlepath") {
                Task { await store.updateSavedView(view) }
            }
            .disabled(isCurrent)
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) {
                Task { await store.deleteSavedView(view) }
            }
        }
    }
}
