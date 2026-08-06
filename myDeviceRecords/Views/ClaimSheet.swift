//
//  ClaimSheet.swift
//  myDeviceRecords
//
//  Moves a set of units through the reward-claim process in one call.
//
//  A claim normally consumes four units under one person. The whole set goes
//  in a single request so a half-applied claim can't happen — and the server
//  refuses outright if any unit in it is blacklisted or non-US, which is the
//  mistake the availability split exists to prevent.
//

import SwiftUI

struct ClaimSheet: View {
    @Environment(InventoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let devices: [Device]
    /// Called when the claim went through, so the list can leave selection mode.
    var onCommitted: () -> Void = {}

    @State private var state: RewardState = .claimed
    @State private var claimedBy = ""
    @State private var claimReference = ""
    @State private var isWorking = false

    private var isExpectedSize: Bool { devices.count == claimGroupSize }

    /// Releasing clears the attribution server-side, so the holder fields are
    /// meaningless — and required for everything else.
    private var canCommit: Bool {
        guard !isWorking, !devices.isEmpty else { return false }
        return state == .free || !claimedBy.trimmed.isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    summaryCard
                    stateCard
                    if state != .free { holderCard }
                    unitsCard
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .ambientBackground()
            .navigationTitle("Reward Claim")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(isWorking)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(state.actionLabel) { commit() }
                        .fontWeight(.semibold)
                        .disabled(!canCommit)
                }
            }
        }
    }

    // MARK: - Summary

    private var summaryCard: some View {
        VStack(spacing: 10) {
            Text("\(devices.count)")
                .metricFont(42)
                .contentTransition(.numericText(value: Double(devices.count)))
            Text(devices.count == 1 ? "unit selected" : "units selected")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            if !isExpectedSize {
                Label(
                    devices.count < claimGroupSize
                        ? "A claim normally takes \(claimGroupSize) units. This one is \(claimGroupSize - devices.count) short."
                        : "A claim normally takes \(claimGroupSize) units. This one has \(devices.count - claimGroupSize) extra.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption.weight(.medium))
                .foregroundStyle(.orange)
                .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .cardSurface(cornerRadius: 22, padding: 20)
    }

    // MARK: - State

    private var stateCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Move to", symbol: "arrow.triangle.branch")
            FlowLayout(spacing: 8) {
                ForEach(RewardState.allCases, id: \.self) { option in
                    FilterChip(
                        label: option.displayName,
                        symbol: option.symbol,
                        tint: option.tint,
                        isOn: state == option
                    ) {
                        withAnimation(.snappy) { state = option }
                    }
                }
            }
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .cardSurface(padding: 18)
    }

    private var detail: String {
        switch state {
        case .free:
            "Releases these units and clears whoever they were claimed for."
        case .reserved:
            "Sets these units aside for a claim that hasn't been submitted yet."
        case .claimed:
            "Records the reward as claimed against these units."
        }
    }

    // MARK: - Holder

    private var holderCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Claimed By", symbol: "person.fill")

            TextField("Holder name", text: $claimedBy)
                .padding(10)
                .background(.background.tertiary, in: .rect(cornerRadius: 12, style: .continuous))

            TextField("Claim reference (optional)", text: $claimReference)
                .padding(10)
                .background(.background.tertiary, in: .rect(cornerRadius: 12, style: .continuous))

            Text("A person can hold more than one claim, so the reference is what tells two of theirs apart.")
                .font(.caption)
                .foregroundStyle(.secondary)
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
                    Badge(
                        text: device.availability.shortName,
                        symbol: device.availability.symbol,
                        tint: device.availability.tint
                    )
                }
                .padding(.vertical, 2)
            }
        }
        .cardSurface(padding: 18)
    }

    // MARK: - Commit

    private func commit() {
        isWorking = true
        Task {
            let ok = await store.setRewardState(
                state,
                for: devices,
                claimedBy: claimedBy,
                claimReference: claimReference
            )
            isWorking = false
            if ok {
                onCommitted()
                dismiss()
            }
            // On failure the store surfaces the server's wording — a 409 here
            // names the units that can't be claimed — and the sheet stays up so
            // the selection isn't lost.
        }
    }
}
