//
//  DashboardView.swift
//  myDeviceRecords
//

import Charts
import SwiftUI

struct DashboardView: View {
    @Environment(InventoryStore.self) private var store
    @Environment(AuthStore.self) private var auth
    @Environment(\.showServerSettings) private var showServerSettings
    @Environment(\.showAccount) private var showAccount

    @Binding var tab: AppTab

    @State private var selectedAngle: Int?
    @State private var appeared = false
    @State private var layout: LayoutWidth = .compact

    private var index: InventoryIndex { store.index }

    private var statusSlices: [(status: DeviceStatus, count: Int)] {
        DeviceStatus.allCases
            .compactMap { status in
                let count = index.byStatus[status] ?? 0
                return count > 0 ? (status, count) : nil
            }
            .sorted { $0.status.stage < $1.status.stage }
    }

    private var selectedStatus: (status: DeviceStatus, count: Int)? {
        guard let selectedAngle else { return nil }
        var upper = 0
        for slice in statusSlices {
            upper += slice.count
            if selectedAngle < upper { return slice }
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    SyncBanner()
                    heroCard
                    statGrid
                    // Two columns wherever there is room for them: iPhone Duo
                    // open, iPhone landscape, iPad. One long column there is a
                    // phone layout stretched across a canvas that isn't one.
                    if layout.cardColumns > 1 {
                        HStack(alignment: .top, spacing: 18) {
                            VStack(spacing: 18) { pipelineCards }
                            VStack(spacing: 18) { breakdownCards }
                        }
                    } else {
                        pipelineCards
                        breakdownCards
                    }
                    SyncFooter()
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
                .frame(maxWidth: layout.contentMaxWidth)
                .frame(maxWidth: .infinity)
            }
            .readLayoutWidth(into: $layout)
            .scrollIndicators(.hidden)
            .refreshable { await store.refresh() }
            .ambientBackground()
            .navigationTitle("Overview")
            .inlineNavigationTitle()
            .navigationDestination(for: Device.self) { DeviceDetailView(device: $0) }
            .toolbar {
                ToolbarItem(placement: .barTrailing) {
                    Menu {
                        Section("Signed in as @\(auth.username)") {
                            Button("Account", systemImage: "person.crop.circle") { showAccount() }
                        }
                        Button("Refresh", systemImage: "arrow.clockwise") {
                            Task { await store.refresh() }
                        }
                        Button("Reload Everything", systemImage: "arrow.triangle.2.circlepath") {
                            Task { await store.refresh(full: true) }
                        }
                        Button("Server Settings", systemImage: "gearshape") { showServerSettings() }
                    } label: {
                        Image(systemName: "person.crop.circle")
                    }
                }
            }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(80))
            withAnimation(.snappy(duration: 0.7)) { appeared = true }
        }
    }

    // MARK: - Columns

    /// Where the stock stands and what to act on.
    @ViewBuilder
    private var pipelineCards: some View {
        rewardCard
        if !billingDue.isEmpty { billingCard }
        if index.nonAppleCount > 0 { fleetCard }
        fulfillmentCard
    }

    /// What the stock is made of, and what came in last.
    @ViewBuilder
    private var breakdownCards: some View {
        modelMixCard
        capacityCard
        finishCard
        recentCard
    }

    // MARK: - Hero

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Total Records")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                    Text("\(index.total)")
                        .metricFont(46)
                        .foregroundStyle(.white)
                        .contentTransition(.numericText(value: Double(index.total)))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("Data Health")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.75))
                    HStack(spacing: 6) {
                        Image(systemName: "heart.fill").font(.caption).foregroundStyle(.white)
                        Text("\(index.healthScore)")
                            .metricFont(28)
                            .foregroundStyle(.white)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text("Deployment rate").font(.caption.weight(.medium))
                    Spacer()
                    Text(index.deploymentRate, format: .percent.precision(.fractionLength(0)))
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                }
                .foregroundStyle(.white.opacity(0.85))

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.22))
                        Capsule()
                            .fill(.white)
                            .frame(width: (appeared ? index.deploymentRate : 0) * proxy.size.width)
                    }
                }
                .frame(height: 9)

                Text("\(index.total - index.notInstalledCount) of \(index.total) units have moved past intake")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.brandGradient, in: .rect(cornerRadius: 26, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(.white.opacity(0.20), lineWidth: 1)
        }
        .shadow(color: Theme.accent.opacity(0.35), radius: 18, y: 10)
    }

    // MARK: - Stats

    private var statGrid: some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 160), spacing: 12)],
            spacing: 12
        ) {
            StatTile(title: "Active", value: index.activeCount, symbol: "checkmark.seal.fill",
                     tint: .mint, caption: "carrier-active") {
                jump { $0.activations = [.active] }
            }
            StatTile(title: "Free to Claim", value: index.freeCount, symbol: "gift.fill",
                     tint: .green, caption: "eligible & unspoken for") {
                jump { $0.availabilities = [.free] }
            }
            StatTile(title: "Available", value: index.availableCount, symbol: "shippingbox.fill",
                     tint: Theme.accent, caption: "clean & uninstalled") {
                jump { $0.statuses = [.notInstalled]; $0.blacklists = [.clean] }
            }
            StatTile(title: "Claimed", value: index.claimedCount, symbol: "flag.pattern.checkered",
                     tint: .purple, caption: "T-Mobile · AT&T · VZ") {
                jump { $0.statuses = [.claimedTMobile, .claimedATT, .claimedVerizon] }
            }
            // Straight to the board rather than a filtered inventory: the
            // board is grouped by holder, which the list can't show.
            StatTile(title: "Tracking", value: index.trackedCount, symbol: "pin.fill",
                     tint: .indigo,
                     caption: index.trackedCount == 0
                        ? "nothing on the board"
                        : "\(index.trackedUnpaidCount) still to pay") {
                tab = .tracking
            }
            StatTile(title: "Flagged", value: index.flaggedCount, symbol: "exclamationmark.triangle.fill",
                     tint: .orange, caption: "needs attention") {
                jump { $0.onlyFlagged = true }
            }
        }
    }

    // MARK: - Reward pipeline

    /// Where the stock stands against reward claims. Distinct from the
    /// fulfillment funnel above: a unit can be fully installed and still be
    /// free to claim against, or blacklisted and still carry a spent claim.
    private var rewardCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(
                title: "Reward Pipeline",
                subtitle: "\(claimGroupSize) units make one claim",
                symbol: "gift.fill"
            )

            HStack(spacing: 10) {
                ForEach(Availability.allCases) { bucket in
                    let count = index.count(of: bucket)
                    Button {
                        jump { $0.availabilities = [bucket] }
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: bucket.symbol)
                                .font(.subheadline)
                                .foregroundStyle(bucket.tint)
                            Text("\(count)")
                                .metricFont(22)
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .contentTransition(.numericText(value: Double(count)))
                            Text(bucket.shortName)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }

            MeterBar(
                value: appeared ? Double(index.freeCount) / Double(max(index.total, 1)) : 0,
                tint: .green
            )

            Text("\(index.freeCount) of \(index.total) units are still free to claim against")
                .font(.caption2)
                .foregroundStyle(.secondary)

            if !index.claimGroupsNeedingAttention.isEmpty {
                let count = index.claimGroupsNeedingAttention.count
                Label(
                    "\(count) claim\(count == 1 ? "" : "s") need\(count == 1 ? "s" : "") attention",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption.weight(.medium))
                .foregroundStyle(.orange)
            }
        }
        .cardSurface(padding: 18)
    }

    // MARK: - Billing cycles

    private var billingDue: [BillingDue] { index.billingDue() }

    /// Lines whose billing date is close or just passed. Only shown when there
    /// is something to show: most of the Apple sheet records no cycle at all.
    private var billingCard: some View {
        let overdue = billingDue.filter(\.isOverdue)
        let shown = Array(billingDue.prefix(5))
        return VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "Billing Cycles",
                subtitle: overdue.isEmpty
                    ? "\(billingDue.count) due in the next 14 days"
                    : "\(overdue.count) overdue · \(billingDue.count - overdue.count) due soon",
                symbol: "calendar.badge.clock",
                tint: overdue.isEmpty ? .teal : .orange
            )

            ForEach(shown) { entry in
                NavigationLink(value: entry.device) {
                    HStack(spacing: 10) {
                        DeviceGlyph(device: entry.device, size: 34)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.device.hasLine
                                 ? entry.device.formattedPhoneNumber
                                 : entry.device.formattedIMEI)
                                .font(.subheadline.weight(.medium))
                                .monospacedDigit()
                            Text(entry.device.isAssigned
                                 ? "\(entry.device.displayAssignee) · \(entry.device.model.shortName)"
                                 : entry.device.model.shortName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(entry.relativeText)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(entry.isOverdue ? .orange : .primary)
                            Text(entry.dueAt.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                if entry.id != shown.last?.id { Divider().opacity(0.5) }
            }

            if billingDue.count > shown.count {
                Button {
                    jump { $0.sort = .billingCycle; $0.sortAscending = true; $0.line = .present }
                } label: {
                    HStack {
                        Text("View all \(billingDue.count)")
                        Image(systemName: "arrow.right")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Theme.accent.opacity(0.12), in: .capsule)
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
        }
        .cardSurface(padding: 18)
    }

    // MARK: - Fleet composition

    /// Only shown once non-Apple stock exists — on an Apple-only inventory
    /// every number here is either the total or zero.
    private var fleetCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Fleet", subtitle: "Tap to filter", symbol: "building.2.fill")

            ForEach(DeviceMake.allCases) { make in
                let count = index.byMake[make] ?? 0
                if count > 0 {
                    Button {
                        jump { $0.makes = [make] }
                    } label: {
                        VStack(spacing: 6) {
                            HStack {
                                Label(make.displayName, systemImage: make.symbol)
                                    .font(.subheadline.weight(.medium))
                                Spacer()
                                Text("\(count)")
                                    .font(.subheadline.weight(.bold))
                                    .monospacedDigit()
                            }
                            MeterBar(
                                value: appeared ? Double(count) / Double(max(index.total, 1)) : 0,
                                tint: make.tint
                            )
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            HStack(spacing: 10) {
                Button {
                    jump { $0.line = .present }
                } label: {
                    fleetStat(
                        value: index.withLineCount, label: "With a line", symbol: "phone.fill",
                        tint: .pink
                    )
                }
                .buttonStyle(.plain)

                Button {
                    jump { $0.sim = .present }
                } label: {
                    fleetStat(
                        value: index.withSIMCount, label: "SIM on file", symbol: "simcard.fill",
                        tint: .teal
                    )
                }
                .buttonStyle(.plain)

                Button {
                    jump { $0.groupBy = .assignee }
                } label: {
                    fleetStat(
                        value: index.assignedCount, label: "Assigned", symbol: "person.fill",
                        tint: Theme.accent
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .cardSurface(padding: 18)
    }

    private func fleetStat(value: Int, label: String, symbol: String, tint: Color) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.subheadline).foregroundStyle(tint)
            Text("\(value)")
                .metricFont(22)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText(value: Double(value)))
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
    }

    // MARK: - Fulfillment

    private var fulfillmentCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Fulfillment", subtitle: "Tap a segment to inspect", symbol: "chart.pie.fill")

            Chart(statusSlices, id: \.status) { slice in
                SectorMark(
                    angle: .value("Units", slice.count),
                    innerRadius: .ratio(0.62),
                    angularInset: 2
                )
                .cornerRadius(6)
                .foregroundStyle(slice.status.tint)
                .opacity(selectedStatus == nil || selectedStatus?.status == slice.status ? 1 : 0.3)
            }
            .chartAngleSelection(value: $selectedAngle)
            .chartLegend(.hidden)
            .frame(height: 210)
            .chartBackground { _ in
                VStack(spacing: 2) {
                    Text("\(selectedStatus?.count ?? index.total)")
                        .metricFont(34)
                        .contentTransition(.numericText())
                    Text(selectedStatus?.status.displayName ?? "All Records")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 110)
                }
                .animation(.snappy(duration: 0.25), value: selectedStatus?.status)
            }

            VStack(spacing: 8) {
                ForEach(statusSlices, id: \.status) { slice in
                    Button {
                        jump { $0.statuses = [slice.status] }
                    } label: {
                        HStack(spacing: 10) {
                            Circle().fill(slice.status.tint).frame(width: 9, height: 9)
                            Text(slice.status.displayName).font(.subheadline)
                            Spacer()
                            Text("\(slice.count)")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                            Text(Double(slice.count) / Double(max(index.total, 1)),
                                 format: .percent.precision(.fractionLength(0)))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(width: 42, alignment: .trailing)
                        }
                        .padding(.vertical, 3)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .cardSurface(padding: 18)
    }

    // MARK: - Model mix

    private var modelMixCard: some View {
        let entries = DeviceModel.allCases
            .compactMap { model -> (DeviceModel, Int)? in
                let count = index.byModel[model] ?? 0
                return count > 0 ? (model, count) : nil
            }
            .sorted { $0.1 > $1.1 }

        return VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Model Mix", symbol: "chart.bar.fill")

            Chart(entries, id: \.0) { entry in
                BarMark(
                    x: .value("Units", appeared ? entry.1 : 0),
                    y: .value("Model", entry.0.shortName)
                )
                .cornerRadius(7)
                .foregroundStyle(Theme.gradient(Theme.accent))
                .annotation(position: .trailing, alignment: .leading) {
                    Text("\(entry.1)")
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(preset: .aligned, position: .leading) { _ in
                    AxisValueLabel().font(.caption.weight(.medium))
                }
            }
            .chartXScale(domain: 0...(Double(entries.first?.1 ?? 1) * 1.18))
            .frame(height: CGFloat(entries.count) * 38 + 12)
        }
        .cardSurface(padding: 18)
    }

    // MARK: - Capacity

    private var capacityCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Capacity Spread", symbol: "internaldrive.fill")
            ForEach(StorageTier.allCases) { tier in
                let count = index.byStorage[tier] ?? 0
                Button {
                    jump { $0.storages = [tier] }
                } label: {
                    VStack(spacing: 6) {
                        HStack {
                            Text(tier.displayName).font(.subheadline.weight(.medium))
                            Spacer()
                            Text("\(count)").font(.subheadline.weight(.bold)).monospacedDigit()
                        }
                        MeterBar(
                            value: appeared ? Double(count) / Double(max(index.total, 1)) : 0,
                            tint: .indigo
                        )
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .cardSurface(padding: 18)
    }

    // MARK: - Finish

    private var finishCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Finishes", subtitle: "Tap to filter", symbol: "paintpalette.fill")
            // Only finishes actually present, and wrapped rather than laid out
            // in one row. The vocabulary is past twenty finishes with the
            // Samsung lineup; a single HStack of fixed 42-point swatches has a
            // minimum width wider than any iPhone, and SwiftUI answers that by
            // widening the whole dashboard column past the screen edges.
            let present = DeviceColor.allCases.filter { (index.byColor[$0] ?? 0) > 0 }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 10)], spacing: 14) {
                ForEach(present) { color in
                    let count = index.byColor[color] ?? 0
                    Button {
                        jump { $0.colors = [color] }
                    } label: {
                        VStack(spacing: 8) {
                            Circle()
                                .fill(Theme.gradient(color.tint))
                                .frame(width: 42, height: 42)
                                .overlay { Circle().strokeBorder(.primary.opacity(0.12), lineWidth: 1) }
                                .shadow(color: color.tint.opacity(0.45), radius: 6, y: 3)
                            Text("\(count)").font(.subheadline.weight(.bold)).monospacedDigit()
                            Text(color.displayName)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .cardSurface(padding: 18)
    }

    // MARK: - Recent

    private var recentDevices: [Device] {
        Array(store.devices.sorted { $0.dateAdded > $1.dateAdded }.prefix(5))
    }

    private var recentCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Recently Added", symbol: "clock.arrow.circlepath")

            ForEach(recentDevices) { device in
                NavigationLink(value: device) {
                    DeviceRow(device: device, issues: store.issues(for: device))
                }
                .buttonStyle(.plain)
                if device.id != recentDevices.last?.id { Divider().opacity(0.5) }
            }

            Button {
                withAnimation { tab = .inventory }
            } label: {
                HStack {
                    Text("View all \(index.total) records")
                    Image(systemName: "arrow.right")
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(Theme.accent.opacity(0.12), in: .capsule)
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .cardSurface(padding: 18)
    }

    // MARK: - Helpers

    private func jump(_ configure: @escaping (inout DeviceQuery) -> Void) {
        store.focus(configure)
        withAnimation(.snappy) { tab = .inventory }
    }
}
