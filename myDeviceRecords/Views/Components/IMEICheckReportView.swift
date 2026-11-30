//
//  IMEICheckReportView.swift
//  myDeviceRecords
//
//  One stored IMEI record check, read back: status, the headline facts, and
//  every field the provider sent. Shared by the per-unit sheet and the
//  fleet-wide IMEI Check tab so a report reads the same wherever it is opened.
//

import SwiftUI

struct IMEICheckReportView: View {
    let check: IMEIRecordCheck
    /// The identifier is the subject on the fleet-wide list; on a unit's own
    /// sheet it is already the title, so it stays out.
    var showsIdentifier = false

    @State private var showingAllFields = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { statusLabel; Spacer(minLength: 8); stamp }
                VStack(alignment: .leading, spacing: 4) { statusLabel; stamp }
            }

            Text(showsIdentifier ? "\(check.query) · \(check.serviceTitle)" : check.serviceTitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)

            if check.status == .unsuccessful {
                Text("The provider has no record for this identifier with this service. Running it again gives the same answer — try a different service.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // What the check can be found by besides its IMEI: the line and
            // SIM of the unit it is about.
            if showsIdentifier {
                if let line = check.phoneNumber, !line.isEmpty {
                    DetailRow(label: "Mobile number", value: Phone.formatDisplay(line), monospaced: true)
                }
                if let sim = check.iccid, !sim.isEmpty {
                    DetailRow(label: "ICCID", value: Phone.formatICCID(sim), monospaced: true)
                }
            }

            ForEach(check.facts) { fact in
                HStack(alignment: .firstTextBaseline) {
                    Text(fact.label).font(.subheadline).foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    Text(fact.value)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(fact.tint ?? .primary)
                        .multilineTextAlignment(.trailing)
                }
            }

            if !check.properties.isEmpty {
                DisclosureGroup("All \(check.properties.count) fields", isExpanded: $showingAllFields) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(check.properties.keys.sorted(), id: \.self) { key in
                            HStack(alignment: .firstTextBaseline) {
                                Text(IMEIRecordCheck.humanize(key))
                                    .font(.caption).foregroundStyle(.secondary)
                                Spacer(minLength: 12)
                                Text(check.properties[key]?.displayText ?? "—")
                                    .font(.caption)
                                    .multilineTextAlignment(.trailing)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                    .padding(.top, 6)
                }
                .font(.subheadline)
            }
        }
        // A different report must not inherit the previous one's expansion.
        .onChange(of: check.id) { showingAllFields = false }
    }

    private var statusLabel: some View {
        HStack(spacing: 8) {
            Text(check.status.displayName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(check.status.tint)
            if check.reused {
                Text("Reused")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.quaternary, in: .capsule)
            }
        }
    }

    private var stamp: some View {
        Text("\(check.createdAt.formatted(date: .abbreviated, time: .shortened)) · $\(check.amount)")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}
