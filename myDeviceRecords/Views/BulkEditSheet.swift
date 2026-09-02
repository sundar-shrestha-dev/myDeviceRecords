//
//  BulkEditSheet.swift
//  myDeviceRecords
//
//  Set the same fields on a selection in one call. Each field is opt-in — a
//  toggle plus a value — so untouched fields stay exactly as they are on
//  every unit. Identity (IMEI, serial, line, SIM) and reward fields are
//  deliberately absent: identity is one-per-unit, and claims go through the
//  Claim sheet, which enforces the eligibility rules.
//

import SwiftUI

struct BulkEditSheet: View {
    @Environment(InventoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let devices: [Device]
    let onDone: () -> Void

    @State private var setStatus = false
    @State private var status: DeviceStatus = .notInstalled
    @State private var setBlacklist = false
    @State private var blacklist: BlacklistState = .clean
    @State private var setLock = false
    @State private var lock: LockState = .unlocked
    @State private var setActivation = false
    @State private var activation: Activation = .active
    @State private var setStorage = false
    @State private var storage: StorageTier = .unknown
    @State private var setColor = false
    @State private var color: DeviceColor = .unknown
    @State private var setCountry = false
    @State private var country = Catalog.defaultCountry
    @State private var setCarrier = false
    @State private var carrier = ""
    @State private var setAssignee = false
    @State private var assignee = ""
    @State private var setNonUS = false
    @State private var isNonUS = false
    @State private var setUsed = false
    @State private var isUsed = false

    @State private var isSaving = false

    /// Wire-named changes, only for the fields switched on.
    private var changes: [String: Any] {
        var payload: [String: Any] = [:]
        if setStatus { payload["status"] = status.rawValue }
        if setBlacklist { payload["blacklist"] = blacklist.rawValue }
        if setLock { payload["lock_state"] = lock.rawValue }
        if setActivation { payload["activation"] = activation.rawValue }
        if setStorage { payload["storage"] = storage.rawValue }
        if setColor { payload["color"] = color.rawValue }
        if setCountry { payload["country"] = country.trimmed.isEmpty ? Catalog.defaultCountry : country.trimmed }
        if setCarrier { payload["carrier"] = carrier.trimmed }
        if setAssignee { payload["assigned_to"] = assignee.trimmed }
        if setNonUS { payload["is_non_us"] = isNonUS }
        if setUsed { payload["is_used"] = isUsed }
        return payload
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("\(devices.count) unit\(devices.count == 1 ? "" : "s") selected. Only the fields you switch on are changed; everything else stays as it is on each unit.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Pipeline") {
                    pickerRow("Status", isOn: $setStatus, selection: $status, cases: DeviceStatus.allCases)
                    pickerRow("Blacklist", isOn: $setBlacklist, selection: $blacklist, cases: BlacklistState.allCases)
                    pickerRow("Activation", isOn: $setActivation, selection: $activation, cases: Activation.allCases)
                    pickerRow("SIM Lock", isOn: $setLock, selection: $lock, cases: LockState.allCases)
                }

                Section("Hardware") {
                    pickerRow("Capacity", isOn: $setStorage, selection: $storage, cases: StorageTier.allCases)
                    pickerRow("Finish", isOn: $setColor, selection: $color, cases: DeviceColor.allCases)
                    toggleRow("Used", isOn: $setUsed, value: $isUsed)
                }

                Section("Logistics") {
                    textRow("Country", isOn: $setCountry, text: $country, prompt: Catalog.defaultCountry)
                    textRow("Carrier", isOn: $setCarrier, text: $carrier, prompt: "e.g. T-Mobile")
                    textRow("Assigned To", isOn: $setAssignee, text: $assignee, prompt: "Holder, or blank to unassign")
                    toggleRow("Non-US unit", isOn: $setNonUS, value: $isNonUS)
                }

                if let message = store.lastError {
                    Section {
                        Text(message).font(.caption).foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Edit \(devices.count) Units")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await apply() }
                    } label: {
                        if isSaving { ProgressView() } else { Text("Apply").fontWeight(.semibold) }
                    }
                    .disabled(changes.isEmpty || isSaving)
                }
            }
            .onAppear { store.clearError() }
        }
    }

    // MARK: - Rows

    private func pickerRow<T: DeviceFacet>(
        _ title: String, isOn: Binding<Bool>, selection: Binding<T>, cases: [T]
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(title, isOn: isOn.animation(.snappy(duration: 0.2)))
            if isOn.wrappedValue {
                Picker(title, selection: selection) {
                    ForEach(cases) { option in
                        Label(option.displayName, systemImage: option.symbol).tag(option)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
            }
        }
    }

    private func textRow(
        _ title: String, isOn: Binding<Bool>, text: Binding<String>, prompt: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(title, isOn: isOn.animation(.snappy(duration: 0.2)))
            if isOn.wrappedValue {
                TextField(prompt, text: text)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
            }
        }
    }

    private func toggleRow(_ title: String, isOn: Binding<Bool>, value: Binding<Bool>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Set \(title)", isOn: isOn.animation(.snappy(duration: 0.2)))
            if isOn.wrappedValue {
                Picker(title, selection: value) {
                    Text("Yes").tag(true)
                    Text("No").tag(false)
                }
                .pickerStyle(.segmented)
            }
        }
    }

    private func apply() async {
        isSaving = true
        defer { isSaving = false }
        if await store.update(devices, changes: changes) {
            onDone()
            dismiss()
        }
    }
}
