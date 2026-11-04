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
    @State private var byodCarrier: Carrier?
    @State private var showingIMEICheck = false
    /// The newest stored IMEI record check, for the summary row. Reloaded
    /// when the sheet closes; the sheet itself holds the full list.
    @State private var latestIMEICheck: IMEIRecordCheck?
    @State private var editingTrackingNote = false

    /// Loaded per unit and reloaded after every edit, so the row just added
    /// by a tap on the status chips is already in the list.
    @State private var history: [DeviceEvent] = []
    @State private var historyFailed = false
    @State private var showingAllHistory = false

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
                trackingCard
                if current.hasLine || current.isAssigned || current.hasSIM { lineCard }
                identityCard
                byodCard
                imeiCheckCard
                hardwareCard
                if !current.remark.isEmpty { notesCard }
                historyCard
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
        .sheet(isPresented: $editingTrackingNote) {
            TrackingNoteSheet(devices: [current]).macSheetFrame(minWidth: 460, minHeight: 480)
        }
        .task(id: current) { await loadHistory() }
        .task(id: current.id) {
            latestIMEICheck = try? await IMEICheckAPI.history(for: current.id, limit: 1).first
        }
        .sheet(isPresented: $showingIMEICheck, onDismiss: {
            Task { latestIMEICheck = try? await IMEICheckAPI.history(for: current.id, limit: 1).first }
        }) {
            IMEICheckSheet(device: current) { updated in
                await store.update(updated)
            }
            .macSheetFrame(minWidth: 560, minHeight: 640)
        }
        .sheet(item: $byodCarrier) { carrier in
            BYODCheckSheet(device: current, carrier: carrier) { updated in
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

    /// The carrier compatibility checks. Offered on every unit with a valid
    /// IMEI — what a network will and won't take is the question that decides
    /// whether a handset is worth anything here.
    ///
    /// Each carrier is its own row because each is its own answer: a unit can
    /// be fine on AT&T and blocked on T-Mobile, and one check must never be
    /// read as covering the others.
    private var byodCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "Carrier checks",
                subtitle: "Ask a carrier whether this IMEI can come onto their network",
                symbol: "antenna.radiowaves.left.and.right"
            )

            if !IMEI.isValid(current.imei) {
                Text("Needs a valid 15-digit IMEI.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Carrier.allCases) { carrier in
                    carrierRow(carrier)
                    if carrier != Carrier.allCases.last { Divider() }
                }
            }
        }
        .cardSurface(padding: 18)
    }

    @ViewBuilder
    private func carrierRow(_ carrier: Carrier) -> some View {
        let record = current.check(from: carrier)

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(carrier.displayName).font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Button(record == nil ? "Check" : "Re-check") { byodCarrier = carrier }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
            }

            // A verdict without its date is worthless: a check from six months
            // ago is a different fact from one taken this morning.
            if let record, let checkedAt = record.checkedAt {
                Text("\(record.verdict.isEmpty ? "Checked" : record.verdict) · \(checkedAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(record.verdict.lowercased().contains("not") ? .red : .green)
                let extras = [record.blockStatus, record.lockStatus, record.deviceName]
                    .filter { !$0.isEmpty }
                if !extras.isEmpty {
                    Text(extras.joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(carrier.approach)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - IMEI record check

    /// Paid reports from imeicheck.net (blacklist, SIM lock, Find My, iCloud).
    /// The card shows the newest one's verdict and date; the sheet runs and
    /// reads them in full.
    private var imeiCheckCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                SectionHeader(
                    title: "IMEI record check",
                    subtitle: "Blacklist, SIM lock, Find My and iCloud · charged per check",
                    symbol: "doc.text.magnifyingglass"
                )
                Button(latestIMEICheck == nil ? "Check" : "Open") { showingIMEICheck = true }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
            }

            if let check = latestIMEICheck {
                Text("\(check.status.displayName) · \(check.serviceTitle) · \(check.createdAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(check.status.tint)
                let headline = [check.blacklistStatus, check.simLock, check.findMy.isEmpty ? "" : "Find My \(check.findMy)"]
                    .filter { !$0.isEmpty }
                if !headline.isEmpty {
                    Text(headline.joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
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

    // MARK: - Tracking & billing

    /// Its own card rather than a line in the reward one: a unit is tracked or
    /// not, and paid or not, independently of everything else about it — which
    /// is the whole point of the board.
    private var trackingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "Tracking & billing",
                subtitle: current.isTracked
                    ? "On the board — its IMEI and line are being watched"
                    : "Not on the board",
                symbol: current.isTracked ? "pin.fill" : "pin.slash"
            )

            if current.isTracked {
                if !current.trackingNote.isEmpty {
                    DetailRow(
                        label: "Note", value: current.trackingNote, symbol: "note.text"
                    )
                }
                if !current.trackedBy.isEmpty {
                    DetailRow(
                        label: "Added By", value: current.trackedBy, symbol: "person.fill"
                    )
                }
                if let trackedAt = current.trackedAt {
                    DetailRow(
                        label: "Added",
                        value: trackedAt.formatted(date: .abbreviated, time: .shortened),
                        symbol: "clock"
                    )
                }
                DetailRow(
                    label: "Grouped Under",
                    value: current.displayAssignee,
                    symbol: current.isAssigned ? "person.fill" : "person.slash.fill",
                    tint: current.isAssigned ? Theme.accent : .secondary
                )
            } else {
                Text("""
                    Tracking a unit puts it on the board under whoever it is assigned to.                     It changes nothing else about the record — not its status, not its                     holder, not its claim.
                    """)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Billing sits in this card rather than beside the line details: it
            // is a fact about the current cycle, not about the SIM, and it is
            // the other half of what the board is watched for.
            Divider()

            HStack(spacing: 8) {
                Text("Line for this cycle").font(.subheadline).foregroundStyle(.secondary)
                Spacer(minLength: 8)
                if let paidAt = current.paidAt {
                    Badge(
                        text: "Paid \(paidAt.formatted(date: .abbreviated, time: .omitted))",
                        symbol: "checkmark.seal.fill",
                        tint: .green
                    )
                } else {
                    Badge(text: "Not marked paid", tint: .secondary)
                }
            }
            if current.isPaid, !current.paidBy.isEmpty {
                DetailRow(label: "Marked By", value: current.paidBy, symbol: "person.fill")
            }

            HStack(spacing: 10) {
                Button {
                    Task { await store.setTracked([current], tracked: !current.isTracked) }
                } label: {
                    Label(
                        current.isTracked ? "Stop Tracking" : "Track",
                        systemImage: current.isTracked ? "pin.slash" : "pin"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                if current.isTracked {
                    Button {
                        editingTrackingNote = true
                    } label: {
                        Label("Note", systemImage: "square.and.pencil")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }

                Button {
                    Task { await store.setPaid([current], paid: !current.isPaid) }
                } label: {
                    Label(
                        current.isPaid ? "Clear Paid" : "Mark Paid",
                        systemImage: current.isPaid ? "seal" : "checkmark.seal"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(current.isPaid ? .secondary : .green)
                // A unit with no line has no bill to settle.
                .disabled(!current.isPaid && !current.hasLine)
            }
            .buttonBorderShape(.capsule)
            .controlSize(.small)
        }
        .cardSurface(padding: 18)
    }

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

    // MARK: - History

    private var historyCard: some View {
        let shown = showingAllHistory ? history : Array(history.prefix(5))
        return VStack(alignment: .leading, spacing: 10) {
            SectionHeader(
                title: "History",
                subtitle: history.isEmpty ? nil : "Tap an entry to see what changed",
                symbol: "clock.arrow.circlepath"
            )

            if historyFailed {
                Text("Couldn't load this unit's history.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if history.isEmpty {
                Text("No changes recorded yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(shown) { event in
                    EventRow(event: event)
                    if event.id != shown.last?.id { Divider().opacity(0.5) }
                }
                if history.count > 5 {
                    Button(showingAllHistory ? "Show fewer" : "Show all \(history.count)") {
                        withAnimation(.snappy) { showingAllHistory.toggle() }
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                    .padding(.top, 2)
                }
            }
        }
        .cardSurface(padding: 18)
    }

    private func loadHistory() async {
        do {
            history = try await InventoryAPI.history(for: current.id)
            historyFailed = false
        } catch {
            historyFailed = history.isEmpty
        }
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
