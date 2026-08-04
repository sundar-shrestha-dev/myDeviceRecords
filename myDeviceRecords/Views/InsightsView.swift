//
//  InsightsView.swift
//  myDeviceRecords
//
//  Data-quality view. The source sheet carries real defects — repeated IMEIs,
//  a 14-digit IMEI, unverified blacklist states — and this screen surfaces
//  them as work items rather than burying them in a spreadsheet column.
//

import SwiftUI
import Charts

struct InsightsView: View {
    @Environment(InventoryStore.self) private var store
    @Binding var tab: AppTab

    @State private var expanded: DeviceIssue?
    @State private var animateScore = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    SyncBanner()
                    scoreCard

                    if store.index.issueSummary.isEmpty {
                        EmptyStateView(
                            title: "Everything checks out",
                            message: "No duplicates, malformed IMEIs, or unverified units in stock.",
                            symbol: "checkmark.seal.fill"
                        )
                        .cardSurface()
                    } else {
                        issueList
                    }

                    countryCard
                    lockCard
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .refreshable { await store.refresh() }
            .ambientBackground()
            .navigationTitle("Health")
            .inlineNavigationTitle()
            .navigationDestination(for: Device.self) { device in
                DeviceDetailView(device: device)
            }
        }
        .task {
            try? await Task.sleep(for: .milliseconds(120))
            withAnimation(.snappy(duration: 0.9)) { animateScore = true }
        }
    }

    // MARK: - Score

    private var scoreColor: Color {
        switch store.index.healthScore {
        case 85...: .green
        case 65..<85: .yellow
        default: .orange
        }
    }

    private var scoreCard: some View {
        VStack(spacing: 16) {
            ZStack {
                Circle()
                    .stroke(scoreColor.opacity(0.15), lineWidth: 16)
                Circle()
                    .trim(from: 0, to: animateScore ? Double(store.index.healthScore) / 100 : 0)
                    .stroke(
                        AngularGradient(
                            colors: [scoreColor.opacity(0.5), scoreColor],
                            center: .center
                        ),
                        style: StrokeStyle(lineWidth: 16, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))

                VStack(spacing: 0) {
                    Text("\(store.index.healthScore)")
                        .metricFont(46)
                        .contentTransition(.numericText(value: Double(store.index.healthScore)))
                    Text("HEALTH SCORE")
                        .font(.caption2.weight(.bold))
                        .tracking(1.1)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 168, height: 168)
            .padding(.top, 6)

            Text(summaryLine)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button {
                store.focus { $0.onlyFlagged = true }
                withAnimation(.snappy) { tab = .inventory }
            } label: {
                Label("Review \(store.index.flaggedDevices.count) flagged units", systemImage: "arrow.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Theme.brandGradient, in: .capsule)
            }
            .buttonStyle(.plain)
            .disabled(store.index.flaggedDevices.isEmpty)
            .opacity(store.index.flaggedDevices.isEmpty ? 0.4 : 1)
        }
        .cardSurface(cornerRadius: 26, padding: 20)
    }

    private var summaryLine: String {
        let flagged = store.index.flaggedDevices.count
        guard flagged > 0 else { return "All \(store.index.total) records are clean and complete." }
        return "\(flagged) of \(store.index.total) records carry at least one flag."
    }

    // MARK: - Issues

    private var issueList: some View {
        VStack(spacing: 12) {
            ForEach(store.index.issueSummary, id: \.issue) { entry in
                issueCard(entry.issue, count: entry.count)
            }
        }
    }

    private func issueCard(_ issue: DeviceIssue, count: Int) -> some View {
        let isOpen = expanded == issue
        let affected = store.index.devices(matching: issue)

        return VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(.snappy(duration: 0.3)) {
                    expanded = isOpen ? nil : issue
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: issue.symbol)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(Theme.gradient(issue.tint), in: .rect(cornerRadius: 11, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(issue.title).font(.subheadline.weight(.semibold))
                        Text(issue.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }

                    Spacer(minLength: 4)

                    Text("\(count)")
                        .metricFont(19)
                        .foregroundStyle(issue.tint)

                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isOpen ? 0 : -90))
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            if isOpen {
                VStack(spacing: 0) {
                    Divider().padding(.bottom, 4)
                    ForEach(affected) { device in
                        NavigationLink(value: device) {
                            HStack(spacing: 10) {
                                DeviceGlyph(device: device, size: 34)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(device.formattedIMEI)
                                        .font(.system(.caption, design: .monospaced))
                                    Text(device.model.displayName)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 6)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .cardSurface(padding: 16)
        .sensoryFeedback(.selection, trigger: isOpen)
    }

    // MARK: - Distribution cards

    /// Countries by volume, biggest first.
    private var countryEntries: [(name: String, count: Int)] {
        store.index.byCountry
            .map { (name: $0.key, count: $0.value) }
            .sorted { $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count }
    }

    private var countryCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Origin", subtitle: "Where stock was sourced", symbol: "globe")

            Chart(countryEntries, id: \.name) { entry in
                BarMark(
                    x: .value("Country", entry.name),
                    y: .value("Units", entry.count)
                )
                .cornerRadius(6)
                .foregroundStyle(entry.name == "Unknown" ? Color.orange : Theme.accent)
                .annotation(position: .top) {
                    Text("\(entry.count)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                }
            }
            .chartYAxis(.hidden)
            .chartXAxis {
                AxisMarks { _ in AxisValueLabel().font(.caption2) }
            }
            .frame(height: 150)
        }
        .cardSurface(padding: 18)
    }

    private var lockCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Carrier Lock", symbol: "lock.fill")

            HStack(spacing: 12) {
                lockStat("Unlocked", count: store.index.total - store.index.lockedCount, tint: .green, symbol: "lock.open.fill")
                lockStat("Locked", count: store.index.lockedCount, tint: .orange, symbol: "lock.fill")
            }

            MeterBar(
                value: store.index.total > 0 ? Double(store.index.lockedCount) / Double(store.index.total) : 0,
                tint: .orange
            )

            Text("\(store.index.lockedCount) unit\(store.index.lockedCount == 1 ? "" : "s") still tied to a carrier and cannot be resold unlocked.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .cardSurface(padding: 18)
    }

    private func lockStat(_ title: String, count: Int, tint: Color, symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Theme.gradient(tint), in: .rect(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 0) {
                Text("\(count)").metricFont(20)
                Text(title).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }
}
