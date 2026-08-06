//
//  FilterSheet.swift
//  myDeviceRecords
//
//  Every facet in one place, with live counts so the user can see what a
//  filter will yield before applying it.
//

import SwiftUI

struct FilterSheet: View {
    @Environment(InventoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var store = store
        let index = store.index

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    // Availability leads: it is the derived bucket the reward
                    // pipeline turns on, and the question asked most often.
                    section("Availability", symbol: "checkmark.circle.fill") {
                        facetChips(Availability.allCases, selection: $store.query.availabilities) {
                            ($0.displayName, $0.symbol, $0.tint, index.count(of: $0))
                        }
                    }

                    section("Manufacturer", symbol: "building.2.fill") {
                        facetChips(DeviceMake.allCases, selection: $store.query.makes) {
                            ($0.displayName, $0.symbol, $0.tint, index.byMake[$0] ?? 0)
                        }
                    }

                    section("Model", symbol: "iphone.gen3") {
                        facetChips(DeviceModel.allCases, selection: $store.query.models) {
                            ($0.shortName, $0.symbol, $0.tint, index.byModel[$0] ?? 0)
                        }
                    }

                    section("Status", symbol: "flag.fill") {
                        facetChips(DeviceStatus.allCases, selection: $store.query.statuses) {
                            ($0.shortName, $0.symbol, $0.tint, index.byStatus[$0] ?? 0)
                        }
                    }

                    section("Capacity", symbol: "internaldrive.fill") {
                        facetChips(StorageTier.allCases, selection: $store.query.storages) {
                            ($0.displayName, $0.symbol, $0.tint, index.byStorage[$0] ?? 0)
                        }
                    }

                    section("Finish", symbol: "paintpalette.fill") {
                        facetChips(DeviceColor.allCases, selection: $store.query.colors) {
                            ($0.displayName, $0.symbol, $0.tint, index.byColor[$0] ?? 0)
                        }
                    }

                    section("Blacklist", symbol: "shield.lefthalf.filled") {
                        facetChips(BlacklistState.allCases, selection: $store.query.blacklists) {
                            ($0.displayName, $0.symbol, $0.tint,
                             $0 == .blacklisted ? index.blacklistedCount : 0)
                        }
                    }

                    section("Activation", symbol: "checkmark.seal.fill") {
                        facetChips(Activation.allCases, selection: $store.query.activations) {
                            ($0.displayName, $0.symbol, $0.tint, index.byActivation[$0] ?? 0)
                        }
                    }

                    section("SIM Lock", symbol: "lock.fill") {
                        facetChips(LockState.allCases, selection: $store.query.locks) {
                            ($0.displayName, $0.symbol, $0.tint,
                             $0 == .locked ? index.lockedCount : index.total - index.lockedCount)
                        }
                    }

                    section("Condition", symbol: "sparkles") {
                        FlowLayout(spacing: 8) {
                            ForEach(ConditionFilter.allCases) { option in
                                FilterChip(
                                    label: option.displayName,
                                    count: option == .used ? index.usedCount
                                         : option == .new ? index.total - index.usedCount : index.total,
                                    tint: .brown,
                                    isOn: store.query.condition == option
                                ) {
                                    store.query.condition = option
                                }
                            }
                        }
                    }

                    section("Line", symbol: "phone.fill") {
                        FlowLayout(spacing: 8) {
                            ForEach(PresenceFilter.allCases) { option in
                                FilterChip(
                                    label: option.label(present: "Has line", absent: "No line"),
                                    count: option == .present ? index.withLineCount
                                         : option == .absent ? index.total - index.withLineCount
                                         : index.total,
                                    tint: .pink,
                                    isOn: store.query.line == option
                                ) {
                                    store.query.line = option
                                }
                            }
                        }
                    }

                    section("SIM on file", symbol: "simcard.fill") {
                        FlowLayout(spacing: 8) {
                            ForEach(PresenceFilter.allCases) { option in
                                FilterChip(
                                    label: option.label(present: "Has SIM", absent: "No SIM"),
                                    count: option == .present ? index.withSIMCount
                                         : option == .absent ? index.total - index.withSIMCount
                                         : index.total,
                                    tint: .teal,
                                    isOn: store.query.sim == option
                                ) {
                                    store.query.sim = option
                                }
                            }
                        }
                    }

                    section("Market", symbol: "globe.americas.fill") {
                        FlowLayout(spacing: 8) {
                            ForEach(MarketFilter.allCases) { option in
                                let nonUS = index.count(of: .nonUS)
                                FilterChip(
                                    label: option.displayName,
                                    count: option == .nonUS ? nonUS
                                         : option == .us ? index.total - nonUS : index.total,
                                    tint: .blue,
                                    isOn: store.query.market == option
                                ) {
                                    store.query.market = option
                                }
                            }
                        }
                    }

                    if !index.assignees.isEmpty {
                        section("Assigned To", symbol: "person.fill") {
                            FlowLayout(spacing: 8) {
                                ForEach(index.assignees, id: \.self) { holder in
                                    FilterChip(
                                        label: holder,
                                        count: index.byAssignee[holder] ?? 0,
                                        tint: Theme.accent,
                                        isOn: store.query.assignees.contains(holder)
                                    ) {
                                        toggle(holder, in: &store.query.assignees)
                                    }
                                }
                            }
                        }
                    }

                    if !index.countries.isEmpty {
                        section("Country", symbol: "globe") {
                            FlowLayout(spacing: 8) {
                                ForEach(index.countries, id: \.self) { country in
                                    FilterChip(
                                        label: country,
                                        count: index.byCountry[country] ?? 0,
                                        isOn: store.query.countries.contains(country)
                                    ) {
                                        toggle(country, in: &store.query.countries)
                                    }
                                }
                            }
                        }
                    }

                    section("Data Issues", symbol: "exclamationmark.triangle.fill") {
                        FlowLayout(spacing: 8) {
                            ForEach(DeviceIssue.allCases) { issue in
                                FilterChip(
                                    label: issue.title,
                                    symbol: issue.symbol,
                                    count: index.issueCounts[issue] ?? 0,
                                    tint: issue.tint,
                                    isOn: store.query.issues.contains(issue)
                                ) {
                                    toggle(issue, in: &store.query.issues)
                                }
                            }
                        }
                    }

                    VStack(spacing: 12) {
                        Toggle(isOn: $store.query.onlyFlagged) {
                            Label(
                                "Only records with a flag",
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .font(.subheadline.weight(.medium))
                        }
                        .tint(.orange)

                        Divider()

                        Toggle(isOn: $store.query.onlyPrimary) {
                            Label("Only primary lines", systemImage: "star.fill")
                                .font(.subheadline.weight(.medium))
                        }
                        .tint(Theme.accent)
                    }
                    .cardSurface(cornerRadius: 16, padding: 14)
                }
                .padding(20)
            }
            .ambientBackground()
            .navigationTitle("Filters")
            .inlineNavigationTitle()
            .safeAreaInset(edge: .bottom) {
                Button {
                    dismiss()
                } label: {
                    Text("Show \(store.results.total) record\(store.results.total == 1 ? "" : "s")")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(Theme.brandGradient, in: .capsule)
                        .contentTransition(.numericText())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 20)
                .padding(.bottom, 10)
                .background(.bar)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Reset") { withAnimation { store.query.clearFilters() } }
                        .disabled(!store.query.hasFilters)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
    }

    // MARK: - Building blocks

    private func toggle<T: Hashable>(_ value: T, in set: inout Set<T>) {
        if set.contains(value) { set.remove(value) } else { set.insert(value) }
    }

    @ViewBuilder
    private func section<Content: View>(
        _ title: String,
        symbol: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: title, symbol: symbol)
            content()
        }
    }

    /// Chips for a facet, showing how many records each value would match.
    private func facetChips<T: DeviceFacet>(
        _ values: [T],
        selection: Binding<Set<T>>,
        describe: @escaping (T) -> (String, String, Color, Int)
    ) -> some View {
        FlowLayout(spacing: 8) {
            ForEach(values) { value in
                let (label, symbol, tint, count) = describe(value)
                FilterChip(
                    label: label,
                    symbol: symbol,
                    count: count,
                    tint: tint,
                    isOn: selection.wrappedValue.contains(value)
                ) {
                    var updated = selection.wrappedValue
                    if updated.contains(value) { updated.remove(value) } else { updated.insert(value) }
                    selection.wrappedValue = updated
                }
                // A facet value with no records can't narrow anything.
                .disabled(count == 0 && !selection.wrappedValue.contains(value))
                .opacity(count == 0 && !selection.wrappedValue.contains(value) ? 0.4 : 1)
            }
        }
    }
}
