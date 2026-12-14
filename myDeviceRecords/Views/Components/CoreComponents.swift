//
//  CoreComponents.swift
//  myDeviceRecords
//
//  The small reusable pieces: badges, chips, meters, tiles, device rows.
//

import SwiftUI

// MARK: - Badge

struct Badge: View {
    let text: String
    var symbol: String?
    var tint: Color = .secondary
    var filled = false

    var body: some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 10, weight: .bold))
            }
            Text(text).font(.caption2.weight(.semibold))
        }
        .foregroundStyle(filled ? .white : tint)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background {
            Capsule().fill(filled ? AnyShapeStyle(Theme.gradient(tint)) : AnyShapeStyle(tint.opacity(0.14)))
        }
        .overlay {
            if !filled { Capsule().strokeBorder(tint.opacity(0.22), lineWidth: 0.5) }
        }
    }
}

// MARK: - Chip

struct FilterChip: View {
    let label: String
    var symbol: String?
    var count: Int?
    var tint: Color = Theme.accent
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol).font(.caption2.weight(.bold))
                }
                Text(label).font(.subheadline.weight(.medium))
                if let count {
                    Text("\(count)")
                        .font(.caption2.weight(.bold))
                        .monospacedDigit()
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            (isOn ? Color.white.opacity(0.25) : tint.opacity(0.15)),
                            in: .capsule
                        )
                }
            }
            .foregroundStyle(isOn ? .white : .primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background {
                Capsule().fill(isOn ? AnyShapeStyle(Theme.gradient(tint)) : AnyShapeStyle(Color.primary.opacity(0.06)))
            }
            .overlay {
                Capsule().strokeBorder(.primary.opacity(isOn ? 0 : 0.10), lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .animation(.snappy(duration: 0.2), value: isOn)
    }
}

// MARK: - Meter

struct MeterBar: View {
    let value: Double
    var tint: Color = Theme.accent
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(tint.opacity(0.14))
                Capsule()
                    .fill(Theme.gradient(tint))
                    .frame(width: max(0, min(1, value)) * proxy.size.width)
            }
        }
        .frame(height: height)
        .animation(.snappy(duration: 0.6), value: value)
    }
}

// MARK: - Stat tile

struct StatTile: View {
    let title: String
    let value: Int
    let symbol: String
    let tint: Color
    var caption: String?
    var action: (() -> Void)?

    @State private var displayed = 0

    var body: some View {
        Button { action?() } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 32, height: 32)
                        .background(Theme.gradient(tint), in: .rect(cornerRadius: 10, style: .continuous))
                    Spacer(minLength: 0)
                    if action != nil {
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.tertiary)
                    }
                }

                Text("\(displayed)")
                    .metricFont(30)
                    .contentTransition(.numericText(value: Double(displayed)))

                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    if let caption {
                        Text(caption).font(.caption2).foregroundStyle(.tertiary)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface()
        }
        .buttonStyle(.plain)
        .disabled(action == nil)
        .task(id: value) {
            try? await Task.sleep(for: .milliseconds(60))
            withAnimation(.snappy(duration: 0.7)) { displayed = value }
        }
    }
}

// MARK: - Empty state

struct EmptyStateView: View {
    let title: String
    let message: String
    var symbol: String = "magnifyingglass"
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 42, weight: .light))
                .foregroundStyle(Theme.brandGradient)
            Text(title).font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .padding(.top, 2)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Device glyph

struct DeviceGlyph: View {
    let device: Device
    var size: CGFloat = 46

    var body: some View {
        if let asset = InventoryProductPhotos.assetName(for: device) {
            Image(asset)
                .resizable()
                .scaledToFit()
                .frame(width: size, height: size)
                .clipShape(.rect(cornerRadius: size * 0.17))
                .accessibilityHidden(true)
        } else {
            fallback
        }
    }

    private var fallback: some View {
        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
            .fill(Theme.gradient(device.color.tint))
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: device.model.symbol)
                    .font(.system(size: size * 0.44, weight: .medium))
                    .foregroundStyle(.white)
            }
            .overlay {
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .strokeBorder(.white.opacity(0.25), lineWidth: 1)
            }
            .shadow(color: device.color.tint.opacity(0.4), radius: 6, y: 3)
    }
}

// MARK: - Device row

struct DeviceRow: View {
    let device: Device
    var issues: [DeviceIssue] = []
    /// Search text, highlighted in the IMEI so a match is visible at a glance.
    var highlight: String = ""

    var body: some View {
        HStack(spacing: 12) {
            DeviceGlyph(device: device)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(device.modelDisplayName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    // A mark rather than a badge: tracking applies to a small
                    // minority of the fleet, and the row already spends its
                    // width on facts true of every unit.
                    if device.isTracked {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.accent)
                            .accessibilityLabel("On the tracking board")
                    }
                    if let worst = issues.max(by: { $0.severity < $1.severity }) {
                        Image(systemName: worst.symbol)
                            .font(.caption2)
                            .foregroundStyle(worst.tint)
                    }
                }

                highlightedIMEI
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(1)

                // The line and its holder only exist on non-Apple stock, so
                // this row stays absent rather than showing empty placeholders
                // for the majority of the inventory.
                if device.hasLine || device.isAssigned {
                    HStack(spacing: 6) {
                        if device.hasLine {
                            Label(device.formattedPhoneNumber, systemImage: "phone.fill")
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        if device.isAssigned {
                            Label(device.assignedTo, systemImage: "person.fill")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                HStack(spacing: 5) {
                    if device.storage != .unknown {
                        Badge(text: device.storage.displayName, tint: .indigo)
                    }
                    Badge(
                        text: device.status.shortName,
                        symbol: device.status.symbol,
                        tint: device.status.tint,
                        filled: true
                    )
                    if device.lock == .locked {
                        Badge(text: "Locked", symbol: "lock.fill", tint: .orange)
                    }
                    if device.isUsed { Badge(text: "Used", tint: .brown) }
                    // Only when true: an "Unpaid" badge on every row would put
                    // a warning colour across the whole list and say nothing,
                    // since most lines are unpaid most of the month.
                    if device.isPaid {
                        Badge(text: "Paid", symbol: "checkmark.seal.fill", tint: .green)
                    }
                }
            }

            Spacer(minLength: 0)

            VStack(alignment: .trailing, spacing: 6) {
                Circle()
                    .fill(device.activation.tint)
                    .frame(width: 8, height: 8)
                    .shadow(color: device.activation.tint.opacity(0.7), radius: 4)
                // Availability is the reward pipeline's headline fact, so it
                // gets the trailing slot. `free` is the resting state and
                // would be noise on nearly every row, so it stays silent.
                if device.availability != .free {
                    Image(systemName: device.availability.symbol)
                        .font(.caption2)
                        .foregroundStyle(device.availability.tint)
                }
                Text(device.displayCountry)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 6)
        .contentShape(.rect)
    }

    /// Bolds the matching run inside the formatted IMEI. Matching is done on
    /// the digits-only form, then mapped back onto the spaced display form so
    /// the highlight lands on the right characters.
    private var highlightedIMEI: Text {
        let needle = IMEI.normalize(highlight)
        let formatted = device.formattedIMEI

        guard !needle.isEmpty, let range = device.imei.range(of: needle) else {
            return Text(formatted).foregroundStyle(.secondary)
        }

        let start = device.imei.distance(from: device.imei.startIndex, to: range.lowerBound)
        let end = start + needle.count

        var result = Text("")
        var digitIndex = 0
        for character in formatted {
            let piece = Text(String(character))
            let styled: Text
            if character.isNumber {
                let isMatch = digitIndex >= start && digitIndex < end
                styled = isMatch
                    ? piece.foregroundStyle(Theme.accent).bold()
                    : piece.foregroundStyle(.secondary)
                digitIndex += 1
            } else {
                styled = piece.foregroundStyle(.secondary)
            }
            // Interpolating one Text into another is the replacement for the
            // deprecated `Text + Text`; per-run styling is preserved.
            result = Text("\(result)\(styled)")
        }
        return result
    }
}

// MARK: - Detail row

struct DetailRow: View {
    let label: String
    let value: String
    var symbol: String?
    var tint: Color = .secondary
    var monospaced = false

    var body: some View {
        HStack(spacing: 10) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.caption)
                    .foregroundStyle(tint)
                    .frame(width: 20)
            }
            Text(label).font(.subheadline).foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Text(value)
                .font(monospaced ? .system(.subheadline, design: .monospaced) : .subheadline)
                .fontWeight(.medium)
                .multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - Flow layout

/// Line-wrapping row of chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > maxWidth, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth == .infinity ? x : maxWidth, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX, x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
