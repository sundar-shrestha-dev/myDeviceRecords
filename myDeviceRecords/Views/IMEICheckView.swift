//
//  IMEICheckView.swift
//  myDeviceRecords
//
//  The IMEI Check tab — the app's side of the web's /imei-check page. Look up
//  any IMEI or serial on imeicheck.net, whether or not it is in the inventory
//  yet, and read back every check ever run.
//
//  Every run is stored by the server with its full report, who ran it and
//  what it cost, so History is the database, not this device. The per-unit
//  IMEICheckSheet is the same feature scoped to one record; this is the
//  fleet-wide view.
//
//  Layout: one column with a Check/History switch on a phone; side by side
//  wherever there is room (iPhone Duo open, iPhone landscape, iPad). State is
//  held in models owned here rather than in the panels, so unfolding a Duo —
//  which swaps one layout for the other — keeps what was typed and the report
//  that was paid for.
//

import SwiftUI

struct IMEICheckView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case check = "Check"
        case history = "History"
        var id: Self { self }
    }

    @State private var mode: Mode = .check
    @State private var catalogue: IMEICheckServices?
    @State private var catalogueError: String?
    @State private var lookup = IMEILookupModel()
    @State private var history = IMEIHistoryModel()
    @State private var layout: LayoutWidth = .compact

    private var sideBySide: Bool { layout.cardColumns > 1 }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if !sideBySide {
                        Picker("View", selection: $mode) {
                            ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }

                    if let catalogueError {
                        Label(
                            "Couldn't load the IMEI check services from the server (\(catalogueError)). The server may not have this feature yet.",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cardSurface(padding: 16)
                    }

                    if sideBySide {
                        HStack(alignment: .top, spacing: 18) {
                            IMEILookupPanel(model: lookup, catalogue: catalogue)
                                .frame(maxWidth: .infinity)
                            IMEIHistoryPanel(model: history, catalogue: catalogue)
                                .frame(maxWidth: .infinity)
                        }
                    } else {
                        switch mode {
                        case .check: IMEILookupPanel(model: lookup, catalogue: catalogue)
                        case .history: IMEIHistoryPanel(model: history, catalogue: catalogue)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
                .frame(maxWidth: layout.contentMaxWidth)
                .frame(maxWidth: .infinity)
            }
            .readLayoutWidth(into: $layout)
            .scrollIndicators(.hidden)
            .dismissKeyboardOnScroll()
            .refreshable { await reload() }
            .ambientBackground()
            .navigationTitle("IMEI Check")
            .inlineNavigationTitle()
            .navigationDestination(for: Device.self) { DeviceDetailView(device: $0) }
            .task { if catalogue == nil { await loadCatalogue() } }
        }
    }

    private func loadCatalogue() async {
        do {
            catalogue = try await IMEICheckAPI.services()
            catalogueError = nil
        } catch {
            catalogueError = error.localizedDescription
        }
    }

    private func reload() async {
        await loadCatalogue()
        await history.load(offset: 0)
    }
}

// MARK: - Models

@Observable
final class IMEILookupModel {
    var input = ""
    var serviceID: Int?
    /// Set once the service is picked by hand; preselection then leaves it alone.
    var serviceChosen = false
    var isRunning = false
    var isApplying = false
    var error: String?
    var result: IMEIRecordCheck?
    /// What has already been asked about the identifier in the field.
    var earlier: [IMEIRecordCheck] = []
    private var earlierFor = ""

    var diagnosis: IMEICheckDiagnosis?
    var isDiagnosing = false
    var diagnosisError: String?

    var identifier: String { IMEICheckIdentifier.normalize(input) }
    var problem: String? { IMEICheckIdentifier.problem(identifier) }
    var isReady: Bool { !identifier.isEmpty && problem == nil }

    /// Every unit carrying the identifier. A duplicate is left unlinked rather
    /// than guessed — the server does the same.
    func matches(in devices: [Device]) -> [Device] {
        guard isReady else { return [] }
        let id = identifier
        return devices.filter { $0.imei == id || $0.imei2 == id || $0.serialNumber.uppercased() == id }
    }

    func preselect(from catalogue: IMEICheckServices?, make: DeviceMake?) {
        guard let catalogue, !serviceChosen else { return }
        serviceID = catalogue.defaults[(make ?? .apple).rawValue] ?? catalogue.services.first?.id
    }

    func loadEarlier() async {
        let id = isReady ? identifier : ""
        guard id != earlierFor else { return }
        earlier = []
        guard !id.isEmpty else { earlierFor = id; return }
        // Debounced: the field changes a keystroke at a time.
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let found = (try? await IMEICheckAPI.history(forIdentifier: id)) ?? []
        guard !Task.isCancelled else { return }
        earlier = found
        earlierFor = id
    }

    func run(device: Device?, refresh: Bool) async {
        guard isReady, let serviceID, !isRunning else { return }
        isRunning = true
        error = nil
        defer { isRunning = false }
        do {
            let check = try await IMEICheckAPI.run(
                identifier: identifier, deviceID: device?.id, serviceID: serviceID, refresh: refresh
            )
            remember(check)
        } catch {
            // The server writes these for a person (balance, rejected IMEI,
            // rate limit), so they are shown as-is.
            self.error = error.localizedDescription
        }
    }

    func refreshPending(_ check: IMEIRecordCheck) async {
        isRunning = true
        error = nil
        defer { isRunning = false }
        do {
            remember(try await IMEICheckAPI.refresh(check))
        } catch {
            self.error = error.localizedDescription
        }
    }

    func apply(_ check: IMEIRecordCheck, to device: Device, store: InventoryStore) async {
        isApplying = true
        defer { isApplying = false }
        await store.update(check.applying(to: device))
        // Cleared so the button doesn't offer a change that has just been made.
        var cleared = check
        cleared.suggested = [:]
        result = cleared
    }

    func diagnose() async {
        isDiagnosing = true
        diagnosisError = nil
        defer { isDiagnosing = false }
        do {
            diagnosis = try await IMEICheckAPI.diagnose()
        } catch {
            diagnosisError = error.localizedDescription
        }
    }

    /// Typing a new identifier drops the report for the old one.
    func inputChanged() {
        result = nil
        error = nil
    }

    private func remember(_ check: IMEIRecordCheck) {
        result = check
        earlier.removeAll { $0.id == check.id }
        earlier.insert(check, at: 0)
    }
}

@Observable
final class IMEIHistoryModel {
    struct Filter: Hashable {
        var text = ""
        var status: IMEIRecordCheck.Status?
        var serviceID: Int?
    }

    static let pageSize = 50

    var filter = Filter()
    var rows: [IMEIRecordCheck] = []
    var total = 0
    var isLoading = false
    var error: String?
    private var loaded: Filter?

    var spent: Double { rows.reduce(0) { $0 + (Double($1.amount) ?? 0) } }
    var isFiltered: Bool { filter != Filter() }

    /// Loads the first page for the current filter, unless it already has —
    /// coming back to the tab keeps the pages already fetched.
    func loadIfNeeded() async {
        guard loaded != filter else { return }
        await load(offset: 0)
    }

    func load(offset: Int) async {
        let requested = filter
        isLoading = true
        error = nil
        defer { isLoading = false }
        do {
            let page = try await IMEICheckAPI.search(
                text: requested.text,
                status: requested.status,
                serviceID: requested.serviceID,
                limit: Self.pageSize,
                offset: offset
            )
            // A slow answer for a filter that has since changed is dropped.
            guard requested == filter else { return }
            rows = offset == 0 ? page.items : rows + page.items.filter { new in !rows.contains { $0.id == new.id } }
            total = page.total
            loaded = requested
        } catch {
            // Superseded by a newer search: URLSession reports that as
            // URLError.cancelled, not CancellationError, so check the task.
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            self.error = error.localizedDescription
        }
    }
}

// MARK: - Check

private struct IMEILookupPanel: View {
    @Bindable var model: IMEILookupModel
    let catalogue: IMEICheckServices?

    @Environment(InventoryStore.self) private var store
    @Environment(AuthStore.self) private var auth
    @State private var scanning: ScanField?

    private var matches: [Device] { model.matches(in: store.devices) }
    private var device: Device? { matches.count == 1 ? matches.first : nil }
    private var isDisabled: Bool { catalogue?.configured == false }
    private var service: IMEICheckService? {
        catalogue?.services.first { $0.id == model.serviceID }
    }
    private var shownEarlier: [IMEIRecordCheck] {
        model.earlier.filter { $0.id != model.result?.id }
    }

    var body: some View {
        VStack(spacing: 16) {
            newCheckCard
            if let error = model.error { errorCard(error) }
            if let result = model.result { reportCard(result) }
            if !shownEarlier.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(
                        title: "Already checked",
                        subtitle: "Earlier reports for this identifier",
                        symbol: "clock.arrow.circlepath"
                    )
                    IMEICheckList(checks: shownEarlier)
                }
                .cardSurface(padding: 18)
            }
            if auth.isAdmin { IMEIConnectionCard(model: model) }
        }
        .task(id: model.isReady ? model.identifier : "") { await model.loadEarlier() }
        .task(id: PreselectKey(hasCatalogue: catalogue != nil, make: device?.make)) {
            model.preselect(from: catalogue, make: device?.make)
        }
        .sheet(item: $scanning) { field in
            ScannerSheet(field: field) { value in
                model.input = value
                model.inputChanged()
            }
            .macSheetFrame(minWidth: 560, minHeight: 520)
        }
    }

    private struct PreselectKey: Hashable {
        let hasCatalogue: Bool
        let make: DeviceMake?
    }

    // MARK: Cards

    private var newCheckCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "New check",
                subtitle: isDisabled
                    ? "Not set up on this server — an admin needs to add the imeicheck.net key"
                    : "Charged per check by imeicheck.net; a recent stored report is reused instead",
                symbol: "doc.text.magnifyingglass"
            )

            VStack(alignment: .leading, spacing: 6) {
                Text("IMEI or serial number")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    TextField("15-digit IMEI, or serial", text: $model.input)
                        .font(.system(.body, design: .monospaced))
                        .uppercaseInput()
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .onSubmit { Task { await model.run(device: device, refresh: false) } }
                        .onChange(of: model.input) { model.inputChanged() }
                    if model.isReady {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .accessibilityLabel("Valid identifier")
                    }
                    Button {
                        scanning = .imei
                    } label: {
                        Image(systemName: "barcode.viewfinder")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Scan IMEI barcode")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(model.isReady ? Color.green.opacity(0.4) : .primary.opacity(0.08))
                }

                if let problem = model.problem {
                    Text(problem)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.orange)
                }
            }

            if model.isReady { matchRow }

            if catalogue?.configured == true {
                VStack(alignment: .leading, spacing: 6) {
                    Picker("Service", selection: serviceSelection) {
                        ForEach(serviceGroups, id: \.label) { group in
                            Section(group.label) {
                                ForEach(group.items) { service in
                                    Text("\(service.title) — $\(service.price)").tag(Optional(service.id))
                                }
                            }
                        }
                    }
                    if let service {
                        Text(service.description)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } else if catalogue == nil {
                ProgressView().frame(maxWidth: .infinity)
            }

            Button {
                Task { await model.run(device: device, refresh: false) }
            } label: {
                HStack {
                    if model.isRunning { ProgressView().controlSize(.small) }
                    Text(runTitle)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
            .disabled(!model.isReady || model.serviceID == nil || isDisabled || model.isRunning)

            if let result = model.result, result.isFinal, result.reused {
                Button("Pay for a Fresh Report") {
                    Task { await model.run(device: device, refresh: true) }
                }
                .font(.caption.weight(.semibold))
                .disabled(model.isRunning)
            }
        }
        .cardSurface(padding: 18)
    }

    private var runTitle: String {
        if model.isRunning { return "Checking…" }
        if let service { return "Run Check · $\(service.price)" }
        return "Run Check"
    }

    /// Records a hand-picked service so preselection stops overriding it.
    private var serviceSelection: Binding<Int?> {
        Binding(
            get: { model.serviceID },
            set: { model.serviceID = $0; model.serviceChosen = true }
        )
    }

    @ViewBuilder
    private var matchRow: some View {
        Group {
            if let device {
                NavigationLink(value: device) {
                    HStack(spacing: 10) {
                        DeviceGlyph(device: device, size: 30)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("In inventory · \(device.model.displayName)")
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                            Text("\(device.isAssigned ? device.displayAssignee : "Unassigned") · the check is saved to this unit")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.tertiary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            } else if matches.count > 1 {
                Text("\(matches.count) inventory units carry this identifier — the check is stored but not linked to one of them.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else {
                Text("Not in the inventory. The check is still stored and can be found under History.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.primary.opacity(0.04), in: .rect(cornerRadius: 12, style: .continuous))
    }

    private func errorCard(_ message: String) -> some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(.subheadline)
            .foregroundStyle(.orange)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface(padding: 16)
    }

    private func reportCard(_ check: IMEIRecordCheck) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Report", subtitle: check.query, symbol: "doc.text.fill")
            IMEICheckReportView(check: check)

            if !check.isFinal {
                Button("Refresh Result") { Task { await model.refreshPending(check) } }
                    .disabled(model.isRunning)
            }

            // Proposed, never applied on its own. The server computes these
            // against the record, so this and the web app offer the same thing.
            if auth.isAdmin, let device, !check.suggested.isEmpty {
                Divider()
                Text("This report disagrees with the record")
                    .font(.subheadline.weight(.semibold))
                ForEach(check.suggested.keys.sorted(), id: \.self) { field in
                    let to = check.suggested[field] ?? ""
                    HStack {
                        Text(field == "blacklist" ? "Blacklist" : "SIM lock")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Spacer()
                        Text(field == "blacklist" ? device.blacklist.displayName : device.lock.displayName)
                            .strikethrough()
                            .foregroundStyle(.secondary)
                        Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
                        Text(field == "blacklist"
                             ? BlacklistState(rawValue: to)?.displayName ?? to
                             : LockState(rawValue: to)?.displayName ?? to)
                            .font(.subheadline.weight(.semibold))
                    }
                }
                Button {
                    Task { await model.apply(check, to: device, store: store) }
                } label: {
                    HStack {
                        if model.isApplying { ProgressView().controlSize(.small) }
                        Text("Apply to the Record")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .disabled(model.isApplying)
            }
        }
        .cardSurface(padding: 18)
    }

    // MARK: Services

    private struct ServiceGroup {
        let label: String
        let items: [IMEICheckService]
    }

    /// By make, then any-make, then the free mocks — as the web picker groups them.
    private var serviceGroups: [ServiceGroup] {
        let services = catalogue?.services ?? []
        var groups: [ServiceGroup] = []
        for make in DeviceMake.allCases {
            let items = services.filter { !$0.isTest && $0.makes.contains(make.rawValue) }
            if !items.isEmpty {
                groups.append(ServiceGroup(label: make == .other ? "Other makes" : make.displayName, items: items))
            }
        }
        let any = services.filter { !$0.isTest && $0.makes.isEmpty }
        if !any.isEmpty { groups.append(ServiceGroup(label: "Any make", items: any)) }
        let mocks = services.filter(\.isTest)
        if !mocks.isEmpty { groups.append(ServiceGroup(label: "Test (free, fake data)", items: mocks)) }
        return groups
    }
}

// MARK: - Provider connection (admin)

/// Checks the server's key against imeicheck.net without charging, and says
/// what to fix: wrong key, this server's IP missing from the whitelist, API
/// disabled, account blocked.
private struct IMEIConnectionCard: View {
    @Bindable var model: IMEILookupModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                SectionHeader(
                    title: "Provider connection",
                    subtitle: "Admin · tests the server's key without charging",
                    symbol: "powerplug.fill"
                )
                Button {
                    Task { await model.diagnose() }
                } label: {
                    if model.isDiagnosing {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Test")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(model.isDiagnosing)
            }

            if let error = model.diagnosisError {
                Text(error).font(.caption).foregroundStyle(.red)
            }

            if let report = model.diagnosis {
                HStack(spacing: 8) {
                    Badge(
                        text: report.ok ? "Connected" : "Not connected",
                        symbol: report.ok ? "checkmark" : "xmark",
                        tint: report.ok ? .green : .red,
                        filled: true
                    )
                    if !report.code.isEmpty {
                        Text(report.code).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                }
                if !report.ok, !report.message.isEmpty {
                    Text(report.message).font(.subheadline)
                }
                ForEach(report.keyProblems ?? [], id: \.self) { problem in
                    Text(problem).font(.caption).foregroundStyle(.orange)
                }
                VStack(spacing: 6) {
                    DetailRow(label: "Key loaded", value: report.keyHint.isEmpty ? "none" : report.keyHint, monospaced: true)
                    DetailRow(label: "Server's outbound IP", value: report.outboundIP.isEmpty ? "unknown" : report.outboundIP, monospaced: true)
                        .contextMenu {
                            Button("Copy IP", systemImage: "doc.on.doc") { Pasteboard.copy(report.outboundIP) }
                        }
                    DetailRow(label: "Endpoint", value: report.baseURL, monospaced: true)
                    if let balance = report.balance {
                        DetailRow(label: "Balance", value: "$\(balance)", monospaced: true)
                    }
                }
                .textSelection(.enabled)
            }
        }
        .cardSurface(padding: 18)
    }
}

// MARK: - History

private struct IMEIHistoryPanel: View {
    @Bindable var model: IMEIHistoryModel
    let catalogue: IMEICheckServices?

    var body: some View {
        VStack(spacing: 16) {
            filterCard

            if let error = model.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardSurface(padding: 16)
            } else if model.rows.isEmpty, !model.isLoading {
                EmptyStateView(
                    title: "No checks yet",
                    message: model.isFiltered
                        ? "Nothing matches those filters."
                        : "Run a check and it will be stored here.",
                    symbol: "clock.arrow.circlepath"
                )
                .cardSurface()
            } else {
                VStack(spacing: 4) {
                    IMEICheckList(checks: model.rows, showsIdentifier: true)
                    if model.rows.count < model.total {
                        Button {
                            Task { await model.load(offset: model.rows.count) }
                        } label: {
                            HStack {
                                if model.isLoading { ProgressView().controlSize(.small) }
                                Text("Load More")
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(model.isLoading)
                        .padding(.top, 8)
                    } else if model.isLoading {
                        ProgressView().padding()
                    }
                }
                .cardSurface(padding: 14)
            }
        }
        // Debounced so a search runs once typing pauses, not per keystroke.
        .task(id: model.filter) {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await model.loadIfNeeded()
        }
    }

    private var filterCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search IMEI, model, carrier, blacklist…", text: $model.filter.text)
                    .autocorrectionDisabled()
                    .noAutocapitalization()
                if !model.filter.text.isEmpty {
                    Button {
                        model.filter.text = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 12, style: .continuous))

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { statusPicker; servicePicker; Spacer(minLength: 0) }
                VStack(alignment: .leading, spacing: 4) { statusPicker; servicePicker }
            }

            Text(summary)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .cardSurface(padding: 16)
    }

    private var statusPicker: some View {
        Picker("Result", selection: $model.filter.status) {
            Text("Any result").tag(IMEIRecordCheck.Status?.none)
            ForEach(IMEIRecordCheck.Status.allCases) { status in
                Text(status.displayName).tag(Optional(status))
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .fixedSize()
    }

    private var servicePicker: some View {
        Picker("Service", selection: $model.filter.serviceID) {
            Text("Any service").tag(Int?.none)
            ForEach(catalogue?.services ?? []) { service in
                Text(service.title).tag(Optional(service.id))
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
    }

    private var summary: String {
        var text = "\(model.total) \(model.total == 1 ? "check" : "checks") stored"
        if !model.rows.isEmpty {
            text += " · " + model.spent.formatted(.currency(code: "USD"))
                + " across the \(model.rows.count) shown"
        }
        return text
    }
}

// MARK: - Shared list

/// Stored checks, each opening in place to its full report.
private struct IMEICheckList: View {
    let checks: [IMEIRecordCheck]
    var showsIdentifier = false

    @Environment(InventoryStore.self) private var store
    @State private var open: UUID?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(checks) { check in
                row(check)
                if check.id != checks.last?.id { Divider().opacity(0.5) }
            }
        }
    }

    private func row(_ check: IMEIRecordCheck) -> some View {
        let isOpen = Binding(
            get: { open == check.id },
            set: { open = $0 ? check.id : nil }
        )
        return DisclosureGroup(isExpanded: isOpen) {
            VStack(alignment: .leading, spacing: 10) {
                IMEICheckReportView(check: check, showsIdentifier: showsIdentifier)
                if let id = check.deviceID, let device = store.devices.first(where: { $0.id == id }) {
                    NavigationLink(value: device) {
                        Label("Open the unit", systemImage: "arrow.right.circle")
                            .font(.caption.weight(.semibold))
                    }
                }
            }
            .padding(.top, 8)
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    if showsIdentifier {
                        Text(check.query)
                            .font(.caption.monospaced())
                            .lineLimit(1)
                    }
                    Text(check.modelDescription.isEmpty
                         ? check.serviceTitle
                         : "\(check.serviceTitle) · \(check.modelDescription)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(check.status.displayName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(check.status.tint)
                    Text(check.createdAt.formatted(.relative(presentation: .named)))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .contentShape(.rect)
        }
        .padding(.vertical, 8)
    }
}
