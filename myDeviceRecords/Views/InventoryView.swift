//
//  InventoryView.swift
//  myDeviceRecords
//
//  The main list: search, filter, sort, group, and export.
//

import SwiftUI

struct InventoryView: View {
    @Environment(InventoryStore.self) private var store
    @Environment(AuthStore.self) private var auth

    @Binding var showingAddSheet: Bool

    @State private var showingFilters = false
    @State private var showingExport = false
    @State private var deleteCandidate: Device?

    /// Multi-select. Started for reward claims — a claim moves four units at
    /// once — and now the way into every batch action: status, edit, delete.
    @State private var isSelecting = false
    @State private var selectedIDs: Set<UUID> = []
    @State private var showingClaimSheet = false
    @State private var showingBulkEdit = false
    @State private var confirmingBulkDelete = false

    /// Saved views: the naming prompt and the manager sheet.
    @State private var namingView = false
    @State private var newViewName = ""
    @State private var showingViewManager = false

    /// Units queued for the mark-used sheet: one from a row, or the selection.
    @State private var markUsedTargets: [Device] = []

    /// Units queued for the tracking-note sheet, the same way.
    @State private var trackingTargets: [Device] = []

    /// The barcode being scanned into the search field — an IMEI off a box or
    /// an ICCID off a SIM carrier.
    @State private var scanning: ScanField?

    private var selectedDevices: [Device] {
        store.devices.filter { selectedIDs.contains($0.id) }
    }

    var body: some View {
        @Bindable var store = store
        let results = store.results

        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                List {
                    Section {
                        SyncBanner()
                            .listRowInsets(.init(top: 4, leading: 16, bottom: 4, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        quickFilters
                            .listRowInsets(.init(top: 2, leading: 16, bottom: 6, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        resultsHeader(results)
                            .listRowInsets(.init(top: 0, leading: 16, bottom: 6, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }

                    if results.isEmpty {
                        Section {
                            emptyState
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }
                    } else {
                        ForEach(results.groups) { group in
                            Section {
                                ForEach(group.devices) { device in
                                    row(device)
                                }
                            } header: {
                                if results.isGrouped { groupHeader(group) }
                            }
                        }
                    }
                }
                .groupedListStyle()
                .refreshable { await store.refresh() }
                .scrollContentBackground(.hidden)
                .ambientBackground()
                .animation(.snappy(duration: 0.28), value: results.groups.map(\.id))

                if !isSelecting { addButton }
            }
            .safeAreaInset(edge: .bottom) {
                if isSelecting { selectionBar }
            }
            .navigationTitle("Inventory")
            .navigationDestination(for: Device.self) { DeviceDetailView(device: $0) }
            .inventorySearchable(
                text: $store.query.searchText,
                prompt: "IMEI, phone, ICCID, holder — or status:installed"
            )
            .searchSuggestions { searchSuggestions }
            .toolbar { toolbarContent }
            .sheet(isPresented: $showingFilters) {
                FilterSheet().mediumSheet()
            }
            .sheet(item: $scanning) { field in
                ScannerSheet(field: field) { value in search(value, scannedAs: field) }
                    .macSheetFrame(minWidth: 560, minHeight: 520)
            }
            .sheet(isPresented: $showingExport) {
                ExportSheet().macSheetFrame(minWidth: 460, minHeight: 520)
            }
            .sheet(isPresented: $showingClaimSheet) {
                ClaimSheet(devices: selectedDevices) {
                    withAnimation(.snappy) {
                        isSelecting = false
                        selectedIDs = []
                    }
                }
                .macSheetFrame(minWidth: 460, minHeight: 560)
            }
            .sheet(isPresented: $showingBulkEdit) {
                BulkEditSheet(devices: selectedDevices) { endSelection() }
                    .macSheetFrame(minWidth: 460, minHeight: 600)
            }
            .sheet(isPresented: $showingViewManager) {
                SavedViewsSheet().macSheetFrame(minWidth: 420, minHeight: 480)
            }
            .alert("Save View", isPresented: $namingView) {
                TextField("Name", text: $newViewName)
                Button("Save") {
                    let name = newViewName
                    Task { await store.saveCurrentView(named: name) }
                }
                .disabled(newViewName.trimmed.isEmpty)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Saves the current search, filters, sort and grouping under a name you can return to.")
            }
            .confirmationDialog(
                "Delete \(selectedIDs.count) units?",
                isPresented: $confirmingBulkDelete,
                titleVisibility: .visible
            ) {
                Button("Move \(selectedIDs.count) to Trash", role: .destructive) {
                    Task {
                        if await store.delete(selectedDevices) { endSelection() }
                    }
                }
            } message: {
                Text("They can be restored from Recently Deleted.")
            }
            .task { await store.loadSavedViews() }
            .sheet(isPresented: .init(
                get: { !markUsedTargets.isEmpty },
                set: { if !$0 { markUsedTargets = [] } }
            )) {
                MarkUsedSheet(devices: markUsedTargets) {
                    withAnimation(.snappy) {
                        // A batch that has moved on stays selected only long
                        // enough to be acted on twice by mistake.
                        if markUsedTargets.count > 1 {
                            isSelecting = false
                            selectedIDs = []
                        }
                        markUsedTargets = []
                    }
                }
                .macSheetFrame(minWidth: 460, minHeight: 520)
            }
            .sheet(isPresented: .init(
                get: { !trackingTargets.isEmpty },
                set: { if !$0 { trackingTargets = [] } }
            )) {
                TrackingNoteSheet(devices: trackingTargets) {
                    withAnimation(.snappy) {
                        if trackingTargets.count > 1 {
                            isSelecting = false
                            selectedIDs = []
                        }
                        trackingTargets = []
                    }
                }
                .macSheetFrame(minWidth: 460, minHeight: 480)
            }
            .confirmationDialog(
                "Delete this unit?",
                isPresented: .init(
                    get: { deleteCandidate != nil },
                    set: { if !$0 { deleteCandidate = nil } }
                ),
                titleVisibility: .visible,
                presenting: deleteCandidate
            ) { device in
                Button("Delete \(device.shortIMEI)", role: .destructive) {
                    Task { await store.delete(device) }
                }
            } message: { device in
                Text("\(device.model.displayName) · \(device.formattedIMEI)")
            }
        }
    }

    // MARK: - Rows

    @ViewBuilder
    private func row(_ device: Device) -> some View {
        if isSelecting {
            selectableRow(device)
        } else {
            navigableRow(device)
        }
    }

    /// In selection mode the row stops being a link — tapping it picks the
    /// unit instead of navigating away mid-claim.
    private func selectableRow(_ device: Device) -> some View {
        let isPicked = selectedIDs.contains(device.id)

        return Button {
            withAnimation(.snappy(duration: 0.2)) {
                if isPicked { selectedIDs.remove(device.id) } else { selectedIDs.insert(device.id) }
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isPicked ? Theme.accent : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
                DeviceRow(
                    device: device,
                    issues: store.issues(for: device),
                    highlight: store.query.searchText
                )
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.secondaryGroupedBackground)
        .sensoryFeedback(.selection, trigger: isPicked)
    }

    private func navigableRow(_ device: Device) -> some View {
        NavigationLink(value: device) {
            DeviceRow(
                device: device,
                issues: store.issues(for: device),
                highlight: store.query.searchText
            )
        }
        .listRowBackground(Color.secondaryGroupedBackground)
        .iosSwipeActions(edge: .trailing, allowsFullSwipe: false) {
            if auth.isAdmin {
                Button(role: .destructive) { deleteCandidate = device } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
        .iosSwipeActions(edge: .leading) {
            // Putting stock into service is the one-swipe move on the non-Apple
            // half of the fleet, the way advancing the pipeline is on the Apple
            // half — so it leads, and only where it means something.
            if auth.isAdmin, !device.make.isApple, !device.isUsed {
                Button {
                    markUsedTargets = [device]
                } label: {
                    Label("Mark Used", systemImage: "checkmark.circle")
                }
                .tint(.green)
            }
            Button {
                Task { await store.advance(device) }
            } label: {
                Label("Advance", systemImage: "arrow.right.circle")
            }
            .tint(Theme.accent)
        }
        .contextMenu {
            Menu("Set Status", systemImage: "flag") {
                ForEach(DeviceStatus.allCases) { status in
                    Button {
                        Task { await store.setStatus(status, for: device) }
                    } label: {
                        Label(status.displayName, systemImage: status.symbol)
                    }
                    .disabled(status == device.status)
                }
            }
            Button("Copy IMEI", systemImage: "doc.on.doc") {
                Pasteboard.copy(device.imei)
            }
            if device.hasLine {
                Button("Copy Phone Number", systemImage: "phone") {
                    Pasteboard.copy(device.formattedPhoneNumber)
                }
            }
            if auth.isAdmin, !device.make.isApple {
                Button(
                    device.isUsed ? "Update Line…" : "Mark Used…",
                    systemImage: "checkmark.circle"
                ) {
                    markUsedTargets = [device]
                }
            }
            Divider()
            // Tracking and billing are shared with the board's own menu, so a
            // row behaves the same wherever it is shown.
            DeviceTrackingActions(device: device) { trackingTargets = [device] }
            Divider()
            Button("Select", systemImage: "checkmark.circle") {
                withAnimation(.snappy) {
                    isSelecting = true
                    selectedIDs = [device.id]
                }
            }
            Divider()
            if auth.isAdmin {
                Button("Delete", systemImage: "trash", role: .destructive) {
                    deleteCandidate = device
                }
            }
        }
    }

    private func groupHeader(_ group: DeviceGroup) -> some View {
        HStack(spacing: 8) {
            Image(systemName: group.symbol)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Theme.gradient(group.tint), in: .rect(cornerRadius: 6, style: .continuous))
            Text(group.title).font(.subheadline.weight(.semibold))
            Spacer()
            Text("\(group.count)")
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .textCase(nil)
        .padding(.vertical, 2)
    }

    // MARK: - Header

    private func resultsHeader(_ results: QueryResult) -> some View {
        let query = store.query
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("\(results.total) of \(store.total)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                Text("·").foregroundStyle(.tertiary)
                Label(
                    query.sort.directionLabel(ascending: query.sortAscending),
                    systemImage: query.sort.symbol
                )
                .font(.caption)
                if query.groupBy != .none {
                    Text("·").foregroundStyle(.tertiary)
                    Label("by \(query.groupBy.displayName)", systemImage: query.groupBy.symbol)
                        .font(.caption)
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(.secondary)

            if !query.summaryChips.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(query.summaryChips, id: \.self) { chip in
                            Text(chip)
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Theme.accent.opacity(0.12), in: .capsule)
                                .foregroundStyle(Theme.accent)
                        }
                        Button {
                            withAnimation { store.query.clearFilters() }
                        } label: {
                            Label("Clear", systemImage: "xmark")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color.red.opacity(0.12), in: .capsule)
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    // MARK: - Selection

    private func endSelection() {
        withAnimation(.snappy) {
            isSelecting = false
            selectedIDs = []
        }
    }

    /// Ineligible units in the selection. The server refuses a claim on the
    /// whole set if one is present, so the Claim button says so up front.
    private var ineligibleSelected: Int {
        selectedDevices.filter { $0.availability.isIneligible }.count
    }

    private var selectionBar: some View {
        let count = selectedIDs.count
        let isExpectedSize = count == claimGroupSize
        let canClaim = count > 0 && ineligibleSelected == 0

        return VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text("\(count) selected")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(count)))

                // A claim normally takes exactly four. This is a nudge, not a
                // rule — the server accepts any size, and an unusual claim is
                // reported rather than blocked.
                if ineligibleSelected > 0 {
                    Text("· \(ineligibleSelected) can't be claimed")
                        .font(.caption)
                        .foregroundStyle(.red)
                } else if count > 0, !isExpectedSize {
                    Text(count < claimGroupSize
                         ? "· \(claimGroupSize - count) short of a claim"
                         : "· \(count - claimGroupSize) over a claim")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                Spacer(minLength: 0)

                Button("All") {
                    withAnimation(.snappy) {
                        selectedIDs = Set(store.results.groups.flatMap(\.devices).map(\.id))
                    }
                }
                .font(.subheadline)
                .disabled(store.results.isEmpty)

                Button("Done") { endSelection() }
                    .font(.subheadline.weight(.semibold))
            }

            HStack(spacing: 8) {
                Button {
                    showingClaimSheet = true
                } label: {
                    Label("Claim", systemImage: "gift.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Theme.brandGradient, in: .capsule)
                }
                .buttonStyle(.plain)
                .disabled(!canClaim)
                .opacity(canClaim ? 1 : 0.4)

                Button {
                    Task {
                        if await store.setRewardState(.free, for: selectedDevices) { endSelection() }
                    }
                } label: {
                    Label("Release", systemImage: "arrow.uturn.backward")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Color.secondary.opacity(0.15), in: .capsule)
                }
                .buttonStyle(.plain)
                .disabled(count == 0)
                .opacity(count == 0 ? 0.4 : 1)
            }

            // Batch actions that aren't about claims. A menu rather than more
            // capsules: three labelled capsules already truncate on an iPhone.
            HStack(spacing: 8) {
                Menu {
                    ForEach(DeviceStatus.allCases) { status in
                        Button {
                            Task {
                                if await store.setStatus(status, for: selectedDevices) { endSelection() }
                            }
                        } label: {
                            Label(status.displayName, systemImage: status.symbol)
                        }
                    }
                } label: {
                    Label("Set Status", systemImage: "flag")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Color.secondary.opacity(0.15), in: .capsule)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .disabled(count == 0)
                .opacity(count == 0 ? 0.4 : 1)

                Menu {
                    Button("Edit Fields…", systemImage: "pencil") { showingBulkEdit = true }
                    // A selection is how the board gets filled and how a bill
                    // gets settled, so both are here rather than only on a row.
                    Button("Track…", systemImage: "pin") {
                        trackingTargets = selectedDevices
                    }
                    if selectedDevices.contains(where: \.isTracked) {
                        Button("Untrack", systemImage: "pin.slash") {
                            Task {
                                if await store.setTracked(selectedDevices, tracked: false) {
                                    endSelection()
                                }
                            }
                        }
                    }
                    Button("Mark Paid", systemImage: "checkmark.seal") {
                        Task {
                            if await store.setPaid(selectedDevices, paid: true) { endSelection() }
                        }
                    }
                    .disabled(!selectedDevices.contains(where: \.hasLine))
                    if selectedDevices.contains(where: \.isPaid) {
                        Button("Clear Paid", systemImage: "seal") {
                            Task {
                                if await store.setPaid(selectedDevices, paid: false) {
                                    endSelection()
                                }
                            }
                        }
                    }
                    if auth.isAdmin {
                        Divider()
                        Button("Mark Used…", systemImage: "checkmark.circle") {
                            markUsedTargets = selectedDevices
                        }
                        Divider()
                        Button("Move to Trash", systemImage: "trash", role: .destructive) {
                            confirmingBulkDelete = true
                        }
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Color.secondary.opacity(0.15), in: .capsule)
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .disabled(count == 0)
                .opacity(count == 0 ? 0.4 : 1)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.bar)
    }

    // MARK: - Quick filters

    private var quickFilters: some View {
        @Bindable var store = store
        return ScrollView(.horizontal) {
            HStack(spacing: 8) {
                FilterChip(
                    label: "Flagged",
                    symbol: "exclamationmark.triangle.fill",
                    count: store.index.flaggedCount,
                    tint: .orange,
                    isOn: store.query.onlyFlagged
                ) {
                    withAnimation { store.query.onlyFlagged.toggle() }
                }

                FilterChip(
                    label: "Free to Claim",
                    symbol: "gift.fill",
                    count: store.index.freeCount,
                    tint: .green,
                    isOn: store.query.availabilities == [.free]
                ) {
                    withAnimation {
                        store.query.availabilities =
                            store.query.availabilities == [.free] ? [] : [.free]
                    }
                }

                FilterChip(
                    label: "Available",
                    symbol: "shippingbox.fill",
                    count: store.index.availableCount,
                    isOn: store.query.statuses == [.notInstalled]
                ) {
                    withAnimation {
                        store.query.statuses = store.query.statuses == [.notInstalled] ? [] : [.notInstalled]
                    }
                }

                FilterChip(
                    label: "Has Line",
                    symbol: "phone.fill",
                    count: store.index.withLineCount,
                    tint: .pink,
                    isOn: store.query.line == .present
                ) {
                    withAnimation {
                        store.query.line = store.query.line == .present ? .any : .present
                    }
                }

                FilterChip(
                    label: "Claimed",
                    symbol: "flag.pattern.checkered",
                    count: store.index.claimedCount,
                    tint: .purple,
                    isOn: store.query.statuses == [.claimedTMobile, .claimedATT, .claimedVerizon]
                ) {
                    let claimed: Set<DeviceStatus> = [.claimedTMobile, .claimedATT, .claimedVerizon]
                    withAnimation {
                        store.query.statuses = store.query.statuses == claimed ? [] : claimed
                    }
                }

                FilterChip(
                    label: "Locked",
                    symbol: "lock.fill",
                    count: store.index.lockedCount,
                    tint: .orange,
                    isOn: store.query.locks == [.locked]
                ) {
                    withAnimation {
                        store.query.locks = store.query.locks == [.locked] ? [] : [.locked]
                    }
                }

                FilterChip(
                    label: "Blacklisted",
                    symbol: "exclamationmark.octagon.fill",
                    count: store.index.blacklistedCount,
                    tint: .red,
                    isOn: store.query.blacklists == [.blacklisted]
                ) {
                    withAnimation {
                        store.query.blacklists = store.query.blacklists == [.blacklisted] ? [] : [.blacklisted]
                    }
                }
            }
            .padding(.horizontal, 2)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - Search suggestions

    @ViewBuilder
    private var searchSuggestions: some View {
        // Only surfaced before the user has typed a scope, so it teaches the
        // syntax without getting in the way afterwards.
        if !store.query.searchText.contains(":") {
            ForEach(SearchTerm.Scope.allCases.filter { $0 != .any }, id: \.self) { scope in
                let keyword = Text("\(scope.rawValue): ")
                    .font(.system(.callout, design: .monospaced))
                let explanation = Text("search \(scope.hint) only")
                    .foregroundStyle(.secondary)
                Text("\(keyword)\(explanation)")
            }
        }
    }

    // MARK: - Empty state

    @ViewBuilder
    private var emptyState: some View {
        if store.total == 0 {
            EmptyStateView(
                title: store.sync.isLoading ? "Loading…" : "No records yet",
                message: store.sync.isLoading
                    ? "Fetching your inventory."
                    : "Add your first unit, or pull to refresh from the server.",
                symbol: "shippingbox",
                actionTitle: store.sync.isLoading ? nil : "Add Device",
                action: store.sync.isLoading ? nil : { showingAddSheet = true }
            )
        } else {
            EmptyStateView(
                title: "No matching units",
                message: "Nothing in stock matches the current search and filters.",
                symbol: "line.3.horizontal.decrease.circle",
                actionTitle: "Clear Filters",
                action: { withAnimation { store.query.clearAll() } }
            )
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .barLeading) { sortMenu }
        ToolbarItem(placement: .barLeading) { viewsMenu }
        ToolbarItem(placement: .barTrailing) { selectButton }
        ToolbarItem(placement: .barTrailing) { groupMenu }
        ToolbarItem(placement: .barTrailing) { scanMenu }
        ToolbarItem(placement: .barTrailing) { filterButton }
        ToolbarItem(placement: .barTrailing) {
            Button { showingExport = true } label: {
                Image(systemName: "square.and.arrow.up")
            }
            .help("Export")
        }
    }

    /// Find a unit from the barcode in hand, rather than typing 20 digits.
    private var scanMenu: some View {
        Menu {
            Button("Scan ICCID", systemImage: "simcard") { scanning = .iccid }
            Button("Scan IMEI", systemImage: "barcode") { scanning = .imei }
        } label: {
            Image(systemName: "barcode.viewfinder")
        }
        .help("Search by a scanned ICCID or IMEI")
        .accessibilityLabel("Search by barcode")
    }

    /// Scoped, so a scanned ICCID only finds the unit carrying that SIM — a
    /// bare 20 digits could otherwise land inside a note or a reference.
    private func search(_ value: String, scannedAs field: ScanField) {
        let scope: SearchTerm.Scope = field == .iccid ? .iccid : .imei
        withAnimation { store.query.searchText = "\(scope.rawValue):\(value)" }
    }

    private var selectButton: some View {
        Button {
            withAnimation(.snappy) {
                isSelecting.toggle()
                if !isSelecting { selectedIDs = [] }
            }
        } label: {
            Image(systemName: isSelecting
                  ? "checkmark.circle.fill"
                  : "checkmark.circle")
        }
        .help(isSelecting ? "Cancel selection" : "Select units")
    }

    /// Saved views: the current query under a name, kept on the server per
    /// account so it follows the user between iPhone and Mac.
    private var viewsMenu: some View {
        Menu {
            if store.savedViews.isEmpty {
                Text("No saved views yet")
            } else {
                ForEach(store.savedViews) { view in
                    Button {
                        withAnimation { store.apply(view) }
                    } label: {
                        if view.query == store.query {
                            Label(view.name, systemImage: "checkmark")
                        } else {
                            Text(view.name)
                        }
                    }
                }
            }
            Divider()
            Button("Save Current View…", systemImage: "bookmark") {
                newViewName = ""
                namingView = true
            }
            .disabled(store.query.isEmpty && store.query.groupBy == .none)
            if !store.savedViews.isEmpty {
                Button("Manage Views…", systemImage: "list.bullet") { showingViewManager = true }
            }
        } label: {
            Image(systemName: store.savedViews.contains { $0.query == store.query }
                  ? "bookmark.fill" : "bookmark")
        }
        .help("Saved views")
    }

    private var sortMenu: some View {
        @Bindable var store = store
        return Menu {
            Picker("Sort by", selection: $store.query.sort) {
                ForEach(SortField.allCases) { field in
                    Label(field.displayName, systemImage: field.symbol).tag(field)
                }
            }
            Divider()
            Picker("Direction", selection: $store.query.sortAscending) {
                Text(store.query.sort.directionLabel(ascending: false)).tag(false)
                Text(store.query.sort.directionLabel(ascending: true)).tag(true)
            }
        } label: {
            Image(systemName: store.query.sortAscending ? "arrow.up" : "arrow.down")
        }
        .help("Sort")
    }

    private var groupMenu: some View {
        @Bindable var store = store
        return Menu {
            Picker("Group by", selection: $store.query.groupBy) {
                ForEach(GroupBy.allCases) { option in
                    Label(option.displayName, systemImage: option.symbol).tag(option)
                }
            }
        } label: {
            Image(systemName: store.query.groupBy == .none
                  ? "rectangle.grid.1x2"
                  : "rectangle.grid.1x2.fill")
        }
        .help("Group")
    }

    private var filterButton: some View {
        Button {
            showingFilters = true
        } label: {
            Image(systemName: store.query.hasFilters
                  ? "line.3.horizontal.decrease.circle.fill"
                  : "line.3.horizontal.decrease.circle")
            .overlay(alignment: .topTrailing) {
                if store.query.activeFilterCount > 0 {
                    Text("\(store.query.activeFilterCount)")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(3)
                        .background(Circle().fill(.red))
                        .offset(x: 8, y: -6)
                }
            }
        }
        .help("Filter")
    }

    private var addButton: some View {
        Button {
            showingAddSheet = true
        } label: {
            Image(systemName: "plus")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(Theme.brandGradient, in: .circle)
                .shadow(color: Theme.accent.opacity(0.45), radius: 12, y: 6)
        }
        .buttonStyle(.plain)
        .padding(.trailing, 20)
        .padding(.bottom, 16)
    }
}
