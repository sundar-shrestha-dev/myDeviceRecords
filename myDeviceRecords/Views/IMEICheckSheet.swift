//
//  IMEICheckSheet.swift
//  myDeviceRecords
//
//  Runs and reads IMEI record checks (imeicheck.net) for one unit. Same
//  behaviour as the web panel: pick a service, run it, read the headline
//  facts, apply what the server suggests — and nothing on the record changes
//  until "Apply" is pressed.
//

import SwiftUI

struct IMEICheckSheet: View {
    let device: Device
    /// Called with a record already carrying the accepted changes.
    var onApply: (Device) async -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(AuthStore.self) private var auth

    @State private var catalogue: IMEICheckServices?
    @State private var serviceID: Int?
    @State private var history: [IMEIRecordCheck] = []
    @State private var selected: IMEIRecordCheck?
    @State private var isRunning = false
    @State private var isApplying = false
    @State private var error: String?
    @State private var showingAllFields = false

    private var options: [IMEICheckService] { catalogue?.offered(for: device.make) ?? [] }
    private var service: IMEICheckService? { options.first { $0.id == serviceID } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    runCard
                    if let error { errorCard(error) }
                    if let selected { resultCard(selected) }
                    if history.count > 1 { historyCard }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .ambientBackground()
            .navigationTitle("IMEI Record Check")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await load() }
        }
    }

    // MARK: - Cards

    private var runCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: device.model.displayName,
                subtitle: device.formattedIMEI,
                symbol: "doc.text.magnifyingglass"
            )

            if let catalogue, !catalogue.configured {
                Text("Not set up on this server — an admin needs to add the imeicheck.net key.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if catalogue == nil {
                ProgressView().frame(maxWidth: .infinity)
            } else {
                Picker("Service", selection: $serviceID) {
                    ForEach(options) { service in
                        Text("\(service.title) — $\(service.price)").tag(Optional(service.id))
                    }
                }

                if let service {
                    Text(service.description)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let days = catalogue?.reuseDays, days > 0 {
                    Text("A report from the last \(days) days is reused instead of charged again.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Button {
                    Task { await run(refresh: false) }
                } label: {
                    HStack {
                        if isRunning { ProgressView().controlSize(.small) }
                        Text(isRunning ? "Checking…" : "Run Check")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .disabled(isRunning || serviceID == nil || (device.imei.isEmpty && device.serialNumber.isEmpty))
            }
        }
        .cardSurface(padding: 18)
    }

    private func errorCard(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.subheadline)
            .foregroundStyle(.orange)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface(padding: 16)
    }

    private func resultCard(_ check: IMEIRecordCheck) -> some View {
        VStack(alignment: .leading, spacing: 12) {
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
                Spacer(minLength: 8)
                Text("\(check.createdAt.formatted(date: .abbreviated, time: .shortened)) · $\(check.amount)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(check.serviceTitle).font(.caption).foregroundStyle(.secondary)

            if !check.isFinal {
                Button("Refresh Result") { Task { await refreshPending(check) } }
                    .disabled(isRunning)
            }
            if check.status == .unsuccessful {
                Text("The provider has no record for this identifier with this service. Running it again gives the same answer — try a different service.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
                DisclosureGroup(
                    "All \(check.properties.count) fields",
                    isExpanded: $showingAllFields
                ) {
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

            // Proposed, never applied on its own. The server computes these
            // against the record, so this and the web app offer the same thing.
            if auth.isAdmin, !check.suggested.isEmpty {
                Divider()
                Text("This report disagrees with the record")
                    .font(.subheadline.weight(.semibold))
                ForEach(check.suggested.keys.sorted(), id: \.self) { field in
                    HStack {
                        Text(field == "blacklist" ? "Blacklist" : "SIM lock")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                        Text(currentValue(field)).strikethrough().foregroundStyle(.secondary)
                        Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
                        Text(suggestedValue(field, check.suggested[field] ?? ""))
                            .font(.subheadline.weight(.semibold))
                    }
                }
                Button {
                    Task { await apply(check) }
                } label: {
                    HStack {
                        if isApplying { ProgressView().controlSize(.small) }
                        Text(check.suggested.count == 1 ? "Apply Change" : "Apply Changes")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .disabled(isApplying)
            }

            if check.isFinal, check.reused, catalogue?.configured == true {
                Button("Pay for a Fresh Report") { Task { await run(refresh: true) } }
                    .font(.caption.weight(.semibold))
                    .disabled(isRunning)
            }
        }
        .cardSurface(padding: 18)
    }

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Earlier reports", symbol: "clock.arrow.circlepath")
            ForEach(history) { check in
                Button {
                    selected = check
                    showingAllFields = false
                } label: {
                    HStack {
                        Text(check.serviceTitle).lineLimit(1)
                        Spacer()
                        Text(check.status.displayName).foregroundStyle(check.status.tint)
                        Text(check.createdAt.formatted(.relative(presentation: .named)))
                            .foregroundStyle(.secondary)
                    }
                    .font(.caption)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .fontWeight(selected?.id == check.id ? .semibold : .regular)
            }
        }
        .cardSurface(padding: 18)
    }

    // MARK: - Labels

    private func currentValue(_ field: String) -> String {
        field == "blacklist" ? device.blacklist.displayName : device.lock.displayName
    }

    private func suggestedValue(_ field: String, _ raw: String) -> String {
        if field == "blacklist" { return BlacklistState(rawValue: raw)?.displayName ?? raw }
        return LockState(rawValue: raw)?.displayName ?? raw
    }

    // MARK: - Actions

    private func load() async {
        async let services = try? IMEICheckAPI.services()
        async let earlier = try? IMEICheckAPI.history(for: device.id)
        catalogue = await services
        serviceID = serviceID ?? catalogue?.defaultService(for: device.make)
        history = await earlier ?? []
        selected = selected ?? history.first
        if catalogue == nil {
            error = "Couldn't load the IMEI check services from the server."
        }
    }

    private func remember(_ check: IMEIRecordCheck) {
        selected = check
        history.removeAll { $0.id == check.id }
        history.insert(check, at: 0)
    }

    private func run(refresh: Bool) async {
        guard let serviceID else { return }
        isRunning = true
        error = nil
        defer { isRunning = false }
        do {
            remember(try await IMEICheckAPI.run(device: device, serviceID: serviceID, refresh: refresh))
        } catch {
            // The server writes these for a person (balance, rejected IMEI,
            // rate limit), so they are shown as-is.
            self.error = error.localizedDescription
        }
    }

    private func refreshPending(_ check: IMEIRecordCheck) async {
        isRunning = true
        error = nil
        defer { isRunning = false }
        do {
            remember(try await IMEICheckAPI.refresh(check))
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func apply(_ check: IMEIRecordCheck) async {
        isApplying = true
        defer { isApplying = false }
        await onApply(check.applying(to: device))
        // The server recomputes suggestions against the record; cleared here
        // so the button doesn't offer a change that has just been made.
        var cleared = check
        cleared.suggested = [:]
        remember(cleared)
    }
}
