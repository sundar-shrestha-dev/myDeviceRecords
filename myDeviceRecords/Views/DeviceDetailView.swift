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
                identityCard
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

            HStack(spacing: 6) {
                Badge(text: current.activation.displayName, symbol: current.activation.symbol,
                      tint: current.activation.tint, filled: true)
                Badge(text: current.blacklist.displayName, symbol: current.blacklist.symbol,
                      tint: current.blacklist.tint, filled: true)
                Badge(text: current.lock.displayName, symbol: current.lock.symbol,
                      tint: current.lock.tint)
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
