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

    /// Multi-select for reward claims. A claim moves four units at once, so
    /// picking them one call at a time is exactly what this avoids.
    @State private var isSelecting = false
    @State private var selectedIDs: Set<UUID> = []
    @State private var showingClaimSheet = false

    /// Units queued for the mark-used sheet: one from a row, or the selection.
    @State private var markUsedTargets: [Device] = []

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
                prompt: "IMEI, phone, holder, note — or status:installed"
            )
            .searchSuggestions { searchSuggestions }
            .toolbar { toolbarContent }
            .sheet(isPresented: $showingFilters) {
                FilterSheet().mediumSheet()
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
        // Ineligible units can never be claimed against, and the server
        // refuses the whole set if one is included, so they can't be picked.
        let isSelectable = !device.availability.isIneligible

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
        .disabled(!isSelectable)
        .opacity(isSelectable ? 1 : 0.45)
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
            Button("Select for a Claim", systemImage: "checkmark.circle") {
                withAnimation(.snappy) {
                    isSelecting = true
                    selectedIDs = [device.id]
                }
            }
            .disabled(device.availability.isIneligible)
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

    private var selectionBar: some View {
        let count = selectedIDs.count
        let isExpectedSize = count == claimGroupSize

        return VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text("\(count) selected")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(count)))

                // A claim normally takes exactly four. This is a nudge, not a
                // rule — the server accepts any size, and an unusual claim is
                // reported rather than blocked.
                if count > 0, !isExpectedSize {
                    Text(count < claimGroupSize
                         ? "· \(claimGroupSize - count) short of a claim"
                         : "· \(count - claimGroupSize) over a claim")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                Spacer(minLength: 0)

                Button("Done") {
                    withAnimation(.snappy) {
                        isSelecting = false
                        selectedIDs = []
                    }
                }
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
                .disabled(count == 0)
                .opacity(count == 0 ? 0.4 : 1)

                Button {
                    Task {
                        let released = selectedDevices
                        if await store.setRewardState(.free, for: released) {
                            withAnimation(.snappy) {
                                isSelecting = false
                                selectedIDs = []
                            }
                        }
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

            // Its own row rather than a third capsule alongside the claim
            // actions: going into service is a separate axis from claiming a
            // reward — a unit is out in the field long before anyone claims
            // against it — and three labelled capsules truncate on an iPhone.
            Button {
                markUsedTargets = selectedDevices
            } label: {
                Label("Mark Used", systemImage: "checkmark.circle")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(Color.secondary.opacity(0.15), in: .capsule)
            }
            .buttonStyle(.plain)
            .disabled(count == 0)
            .opacity(count == 0 ? 0.4 : 1)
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
        ToolbarItem(placement: .barTrailing) { selectButton }
        ToolbarItem(placement: .barTrailing) { groupMenu }
        ToolbarItem(placement: .barTrailing) { filterButton }
        ToolbarItem(placement: .barTrailing) {
            Button { showingExport = true } label: {
                Image(systemName: "square.and.arrow.up")
            }
            .help("Export")
        }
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
        .help(isSelecting ? "Cancel selection" : "Select units for a claim")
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
