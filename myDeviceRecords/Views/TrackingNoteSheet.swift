//
//  TrackingNoteSheet.swift
//  myDeviceRecords
//
//  Why these units are being watched, in one line.
//
//  Asked at the moment of the move, because that is when the reason is known.
//  Optional: a unit worth watching is worth watching whether or not anybody has
//  the words for it yet, so the sheet commits with an empty note just as
//  happily.
//

import SwiftUI

struct TrackingNoteSheet: View {
    @Environment(InventoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let devices: [Device]
    /// Called once the change went through, so the caller can clear its queue.
    var onCommitted: () -> Void = {}

    @State private var note = ""
    @State private var isWorking = false

    /// Matches the column on the server; a note is a line, not a document.
    private let noteLimit = 256

    private var isEditing: Bool { devices.allSatisfy(\.isTracked) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    summaryCard
                    noteCard
                    if devices.count > 1 { unitsCard }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .ambientBackground()
            .navigationTitle(isEditing ? "Tracking Note" : "Track")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(isWorking)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isEditing ? "Save" : "Track") { commit() }
                        .fontWeight(.semibold)
                        .disabled(isWorking || devices.isEmpty)
                }
            }
            .onAppear {
                // Seeded from the unit itself when there is exactly one, which
                // makes this the edit path as well as the create one.
                note = devices.count == 1 ? devices[0].trackingNote : ""
            }
        }
    }

    private var summaryCard: some View {
        VStack(spacing: 8) {
            if let only = devices.first, devices.count == 1 {
                DeviceGlyph(device: only, size: 56)
                Text(only.model.displayName).font(.headline)
                Text(only.formattedIMEI)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                if only.hasLine {
                    Text(only.formattedPhoneNumber)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("\(devices.count)")
                    .metricFont(42)
                    .contentTransition(.numericText(value: Double(devices.count)))
                Text("units under one note")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .cardSurface(cornerRadius: 22, padding: 20)
    }

    private var noteCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "Note",
                subtitle: "Optional — why this needs watching",
                symbol: "note.text"
            )

            TextField("e.g. line bills on the 14th — confirm before it renews", text: $note, axis: .vertical)
                .lineLimit(1...3)
                .padding(10)
                .background(.background.tertiary, in: .rect(cornerRadius: 12, style: .continuous))
                .onChange(of: note) { _, updated in
                    if updated.count > noteLimit { note = String(updated.prefix(noteLimit)) }
                }

            Text("Kept only while the unit is on the board — taking it off clears the note.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .cardSurface(padding: 18)
    }

    private var unitsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Units", symbol: "shippingbox.fill")
            ForEach(devices) { device in
                HStack(spacing: 10) {
                    DeviceGlyph(device: device, size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(device.formattedIMEI)
                            .font(.system(.caption, design: .monospaced))
                        Text(device.model.displayName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if device.isTracked {
                        Badge(text: "On the board", symbol: "pin.fill", tint: Theme.accent)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .cardSurface(padding: 18)
    }

    private func commit() {
        isWorking = true
        Task {
            let ok = await store.setTracked(devices, tracked: true, note: note.trimmed)
            isWorking = false
            if ok {
                onCommitted()
                dismiss()
            }
            // On failure the store surfaces the server's wording and the sheet
            // stays up, so the note isn't lost.
        }
    }
}

#Preview {
    TrackingNoteSheet(devices: Array(SampleData.devices().prefix(2)))
        .environment(InventoryStore.preview())
}
