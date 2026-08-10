//
//  MarkUsedSheet.swift
//  myDeviceRecords
//
//  Marks stock used, and takes the two facts that go with it.
//
//  A unit doesn't become "used" on its own — someone took it and put a line on
//  it. Asking for the number and the holder at the moment of the change is the
//  only point where that is still known, so the fields are part of the action
//  rather than an edit somebody is meant to remember afterwards.
//
//  Both are pre-filled with placeholders, because the common case is a unit
//  going out before its line has been provisioned. A recorded placeholder is
//  honest — it reads as pending — where a blank field is indistinguishable from
//  stock nobody has touched.
//

import SwiftUI

struct MarkUsedSheet: View {
    @Environment(InventoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let devices: [Device]
    /// Called once the change went through, so the list can leave selection mode.
    var onCommitted: () -> Void = {}

    @State private var phoneNumber = ""
    @State private var assignedTo = ""
    @State private var isWorking = false

    /// Ten digits or nothing: a half-typed number saved as-is is worse than the
    /// placeholder, because it reads as a real line.
    private var isPhoneValid: Bool { Phone.normalize(phoneNumber).count == 10 }

    private var canCommit: Bool {
        !isWorking && !devices.isEmpty && isPhoneValid && !assignedTo.trimmed.isEmpty
    }

    private var isPlaceholderLine: Bool {
        Phone.normalize(phoneNumber) == Catalog.placeholderPhone
            || assignedTo.trimmed == Catalog.placeholderHolder
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    summaryCard
                    lineCard
                    if devices.count > 1 { unitsCard }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .ambientBackground()
            .navigationTitle("Mark Used")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(isWorking)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Mark Used") { commit() }
                        .fontWeight(.semibold)
                        .disabled(!canCommit)
                }
            }
            .onAppear(perform: seed)
        }
    }

    // MARK: - Summary

    private var summaryCard: some View {
        VStack(spacing: 8) {
            if let only = devices.first, devices.count == 1 {
                DeviceGlyph(device: only, size: 56)
                Text(only.model.displayName).font(.headline)
                Text(only.formattedIMEI)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
            } else {
                Text("\(devices.count)")
                    .metricFont(42)
                    .contentTransition(.numericText(value: Double(devices.count)))
                Text("units going into service")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .cardSurface(cornerRadius: 22, padding: 20)
    }

    // MARK: - Line

    private var lineCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "Line",
                subtitle: "Who is carrying it, on what number",
                symbol: "phone.fill"
            )

            TextField(Phone.formatDisplay(Catalog.placeholderPhone), text: $phoneNumber)
                .phoneKeyboard()
                .font(.system(.body, design: .monospaced))
                .padding(10)
                .background(.background.tertiary, in: .rect(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(isPhoneValid ? .clear : Color.orange.opacity(0.7), lineWidth: 1.5)
                }

            if !isPhoneValid {
                Text("Ten digits. Leave the placeholder if the line isn't provisioned yet.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }

            TextField("Name or initials", text: $assignedTo)
                .padding(10)
                .background(.background.tertiary, in: .rect(cornerRadius: 12, style: .continuous))

            if isPlaceholderLine {
                Text("Saving with the placeholder is fine — the unit reads as used and pending, and the real line can be filled in later from its record.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .cardSurface(padding: 18)
    }

    // MARK: - Units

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
                    if device.isUsed {
                        Badge(text: "Already used", tint: .secondary)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .cardSurface(padding: 18)
    }

    // MARK: - Commit

    /// Seeded from the unit itself when it already carries a line — this is
    /// also the fix-up path for a record marked used against placeholders.
    private func seed() {
        let existingPhone = devices.count == 1 ? devices[0].phoneNumber.trimmed : ""
        let existingHolder = devices.count == 1 ? devices[0].assignedTo.trimmed : ""
        phoneNumber = Phone.formatDisplay(
            existingPhone.isEmpty ? Catalog.placeholderPhone : existingPhone
        )
        assignedTo = existingHolder.isEmpty ? Catalog.placeholderHolder : existingHolder
    }

    private func commit() {
        isWorking = true
        Task {
            let ok = await store.markUsed(
                devices,
                phoneNumber: Phone.normalize(phoneNumber),
                assignedTo: assignedTo.trimmed
            )
            isWorking = false
            if ok {
                onCommitted()
                dismiss()
            }
            // On failure the store surfaces the server's wording and the sheet
            // stays up, so the selection isn't lost.
        }
    }
}

#Preview {
    MarkUsedSheet(devices: Array(SampleData.devices().prefix(3)))
        .environment(InventoryStore.preview())
}
