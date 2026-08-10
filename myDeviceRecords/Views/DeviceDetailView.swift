//
//  DeviceDetailView.swift
//  myDeviceRecords
//

import SwiftUI

struct DeviceDetailView: View {
    @Environment(InventoryStore.self) private var store
    @Environment(AuthStore.self) private var auth
    @Environment(\.dismiss) private var dismiss

    let device: Device

    @State private var showingEditor = false
    @State private var copied = false
    @State private var confirmingDelete = false
    @State private var showingBYOD = false

    /// Always read through the store so edits reflect immediately.
    private var current: Device {
        store.devices.first { $0.id == device.id } ?? device
    }

    private var issues: [DeviceIssue] { store.issues(for: current) }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                SyncBanner()
                header
                if !issues.isEmpty { issueCard }
                pipelineCard
                rewardCard
                if current.hasLine || current.isAssigned || current.hasSIM { lineCard }
                identityCard
                byodCard
                hardwareCard
                if !current.remark.isEmpty { notesCard }
                if auth.isAdmin { deleteButton }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .ambientBackground()
        .navigationTitle(current.shortIMEI)
        .inlineNavigationTitle()
        .toolbar {
            ToolbarItem(placement: .barTrailing) {
                Button("Edit") { showingEditor = true }.fontWeight(.semibold)
            }
        }
        .sheet(isPresented: $showingEditor) {
            DeviceFormView(mode: .edit(current)).macSheetFrame()
        }
        .sheet(isPresented: $showingBYOD) {
            BYODCheckSheet(device: current) { updated in
                await store.update(updated)
            }
            .macSheetFrame(minWidth: 620, minHeight: 720)
        }
        .confirmationDialog("Delete this unit?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                let doomed = current
                dismiss()
                Task { await store.delete(doomed) }
            }
        } message: {
            Text("\(current.model.displayName) · \(current.formattedIMEI)")
        }
    }

    // MARK: - BYOD

    /// T-Mobile's public compatibility check for this IMEI. Offered on every
    /// unit with a valid one — what the network will and won't take is the
    /// question that decides whether a handset is worth anything here.
    private var byodCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "Carrier check",
                subtitle: "Ask T-Mobile whether this IMEI can come onto their network",
                symbol: "antenna.radiowaves.left.and.right"
            )

            Button {
                showingBYOD = true
            } label: {
                Label("Check T-Mobile BYOD", systemImage: "arrow.up.forward.app.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(Color.secondary.opacity(0.15), in: .capsule)
            }
            .buttonStyle(.plain)
            .disabled(!IMEI.isValid(current.imei))
            .opacity(IMEI.isValid(current.imei) ? 1 : 0.45)

            if !IMEI.isValid(current.imei) {
                Text("Needs a valid 15-digit IMEI.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .cardSurface(padding: 18)
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 14) {
            DeviceGlyph(device: current, size: 84).padding(.top, 8)

            VStack(spacing: 4) {
                Text(current.model.displayName).font(.title2.weight(.bold))
                Text("\(current.storage.displayName) · \(current.color.displayName)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Button {
                Pasteboard.copy(current.imei)
                withAnimation(.snappy) { copied = true }
                Task {
                    try? await Task.sleep(for: .seconds(1.6))
                    withAnimation(.snappy) { copied = false }
                }
            } label: {
                HStack(spacing: 8) {
                    Text(current.formattedIMEI)
                        .font(.system(.subheadline, design: .monospaced).weight(.medium))
                    Image(systemName: copied ? "checkmark.circle.fill" : "doc.on.doc")
                        .font(.caption)
                        .contentTransition(.symbolEffect(.replace))
                }
                .foregroundStyle(copied ? .green : Theme.accent)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background((copied ? Color.green : Theme.accent).opacity(0.12), in: .capsule)
            }
            .buttonStyle(.plain)

            FlowLayout(spacing: 6) {
                Badge(text: current.availability.displayName, symbol: current.availability.symbol,
                      tint: current.availability.tint, filled: true)
                Badge(text: current.activation.displayName, symbol: current.activation.symbol,
                      tint: current.activation.tint, filled: true)
                Badge(text: current.blacklist.displayName, symbol: current.blacklist.symbol,
                      tint: current.blacklist.tint, filled: true)
                Badge(text: current.lock.displayName, symbol: current.lock.symbol,
                      tint: current.lock.tint)
                if current.isNonUS {
                    Badge(text: "Non-US", symbol: "globe.badge.chevron.backward", tint: .blue)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .cardSurface(cornerRadius: 26, padding: 20)
    }

    // MARK: - Issues

    private var issueCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "\(issues.count) Flag\(issues.count == 1 ? "" : "s")",
                subtitle: "Resolve before this unit ships",
                symbol: "exclamationmark.triangle.fill",
                tint: .orange
            )
            ForEach(issues) { issue in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: issue.symbol)
                        .font(.subheadline)
                        .foregroundStyle(issue.tint)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(issue.title).font(.subheadline.weight(.semibold))
                        Text(issue.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .cardSurface(padding: 18)
        .overlay {
            RoundedRectangle(cornerRadius: Theme.cardCornerRadius, style: .continuous)
                .strokeBorder(.orange.opacity(0.4), lineWidth: 1)
        }
    }

    // MARK: - Pipeline

    private var pipelineCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Status", subtitle: "Tap to move this unit", symbol: "arrow.triangle.branch")
            FlowLayout(spacing: 8) {
                ForEach(DeviceStatus.allCases) { status in
                    FilterChip(
                        label: status.shortName,
                        symbol: status.symbol,
                        tint: status.tint,
                        isOn: current.status == status
                    ) {
                        Task { await store.setStatus(status, for: current) }
                    }
                }
            }
        }
        .cardSurface(padding: 18)
    }

    // MARK: - Reward

    private var rewardCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "Reward",
                subtitle: current.availability.detail,
                symbol: "gift.fill",
                tint: current.availability.tint
            )

            DetailRow(
                label: "Availability",
                value: current.availability.displayName,
                symbol: current.availability.symbol,
                tint: current.availability.tint
            )
            DetailRow(
                label: "Reward State",
                value: current.rewardState.displayName,
                symbol: current.rewardState.symbol,
                tint: current.rewardState.tint
            )

            if !current.claimedBy.isEmpty {
                DetailRow(label: "Claimed By", value: current.claimedBy, symbol: "person.fill")
            }
            if !current.claimReference.isEmpty {
                DetailRow(
                    label: "Reference",
                    value: current.claimReference,
                    symbol: "number.square.fill",
                    monospaced: true
                )
            }
            if let claimedAt = current.claimedAt {
                DetailRow(
                    label: "Claimed",
                    value: claimedAt.formatted(date: .abbreviated, time: .omitted),
                    symbol: "calendar.badge.checkmark"
                )
            }

            // The reward state stays on the record even when the unit has gone
            // ineligible — that history is what makes a claim auditable — so
            // the conflict has to be stated rather than hidden.
            if current.availability.isIneligible, current.rewardState != .free {
                Label(
                    "Still recorded against a claim, but no longer usable for one.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption.weight(.medium))
                .foregroundStyle(.orange)
            }
        }
        .cardSurface(padding: 18)
    }

    // MARK: - Line

    private var lineCard: some View {
        VStack(spacing: 12) {
            SectionHeader(title: "Line", symbol: "phone.fill")

            if current.hasLine {
                DetailRow(
                    label: "Number",
                    value: current.formattedPhoneNumber,
                    symbol: "phone.fill",
                    monospaced: true
                )
            }
            if current.hasSIM {
                DetailRow(
                    label: "ICCID",
                    value: current.formattedICCID,
                    symbol: "simcard.fill",
                    monospaced: true
                )
            }
            DetailRow(
                label: "Assigned To",
                value: current.displayAssignee,
                symbol: current.isAssigned ? "person.fill" : "person.slash.fill",
                tint: current.isAssigned ? Theme.accent : .secondary
            )
            if current.isPrimary {
                DetailRow(label: "Primary Line", value: "Yes", symbol: "star.fill", tint: .yellow)
            }
            if !current.imei2.isEmpty {
                DetailRow(
                    label: "Second IMEI",
                    value: current.formattedIMEI2,
                    symbol: "number",
                    monospaced: true
                )
            }
            if !current.serialNumber.isEmpty {
                DetailRow(
                    label: "Serial",
                    value: current.serialNumber,
                    symbol: "barcode",
                    monospaced: true
                )
            }
        }
        .cardSurface(padding: 18)
    }

    // MARK: - Identity

    private var identityCard: some View {
        let valid = IMEI.isValid(current.imei)
        return VStack(spacing: 12) {
            SectionHeader(title: "Identity", symbol: "person.text.rectangle.fill")
            DetailRow(label: "IMEI", value: current.imei, symbol: "number", monospaced: true)
            DetailRow(
                label: "Checksum",
                value: valid ? "Valid" : "Invalid",
                symbol: valid ? "checkmark.seal.fill" : "xmark.seal.fill",
                tint: valid ? .green : .red
            )
            DetailRow(label: "Country", value: current.displayCountry, symbol: "globe")
            DetailRow(
                label: "Carrier",
                value: current.carrier.isEmpty ? "—" : current.carrier,
                symbol: "antenna.radiowaves.left.and.right"
            )
            DetailRow(
                label: "Added",
                value: current.dateAdded.formatted(date: .abbreviated, time: .omitted),
                symbol: "calendar"
            )
        }
        .cardSurface(padding: 18)
    }

    // MARK: - Hardware

    private var hardwareCard: some View {
        VStack(spacing: 12) {
            SectionHeader(title: "Hardware", symbol: "cpu.fill")
            DetailRow(
                label: "Manufacturer",
                value: current.make.displayName,
                symbol: current.make.symbol,
                tint: current.make.tint
            )
            DetailRow(label: "Model", value: current.model.displayName, symbol: current.model.symbol)
            DetailRow(label: "Capacity", value: current.storage.displayName, symbol: "internaldrive")
            HStack(spacing: 10) {
                Image(systemName: "paintpalette")
                    .font(.caption).foregroundStyle(.secondary).frame(width: 20)
                Text("Finish").font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Circle().fill(current.color.tint).frame(width: 14, height: 14)
                    .overlay { Circle().strokeBorder(.primary.opacity(0.15), lineWidth: 1) }
                Text(current.color.displayName).font(.subheadline.weight(.medium))
            }
            DetailRow(
                label: "Condition",
                value: current.isUsed ? "Used" : "New",
                symbol: current.isUsed ? "arrow.triangle.2.circlepath" : "sparkles",
                tint: current.isUsed ? .brown : .mint
            )
        }
        .cardSurface(padding: 18)
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Notes", symbol: "note.text")
            Text(current.remark)
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .cardSurface(padding: 18)
    }

    private var deleteButton: some View {
        Button(role: .destructive) {
            confirmingDelete = true
        } label: {
            Label("Delete Unit", systemImage: "trash")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(Color.red.opacity(0.12), in: .capsule)
                .foregroundStyle(.red)
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
    }
}
