//
//  EventRow.swift
//  myDeviceRecords
//
//  One line of the audit trail, shared by the unit's history card and the
//  inventory-wide activity feed.
//

import SwiftUI

struct EventRow: View {
    let event: DeviceEvent
    /// Shown in the feed, where every row is a different unit; hidden on a
    /// unit's own history where it would repeat on every line.
    var showsIMEI = false

    @State private var expanded = false

    private var hasDiff: Bool { !event.changes.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: event.symbol)
                    .font(.subheadline)
                    .foregroundStyle(event.tint)
                    .frame(width: 22)

                VStack(alignment: .leading, spacing: 2) {
                    Text(event.title)
                        .font(.subheadline.weight(.semibold))
                    HStack(spacing: 4) {
                        Text(event.actorDisplay)
                        Text("·")
                        Text(event.createdAt.formatted(.relative(presentation: .named)))
                        if showsIMEI, !event.imei.isEmpty {
                            Text("·")
                            Text(event.imei.suffix(6)).monospaced()
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    if event.hasDetail {
                        Text(event.detail)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }

                Spacer(minLength: 4)

                if hasDiff {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }
            }
            .contentShape(.rect)
            .onTapGesture {
                guard hasDiff else { return }
                withAnimation(.snappy(duration: 0.2)) { expanded.toggle() }
            }

            if expanded {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(event.changeLines) { line in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(line.field)
                                .font(.caption.weight(.medium))
                                .frame(minWidth: 88, alignment: .leading)
                            Text(line.from)
                                .foregroundStyle(.secondary)
                                .strikethrough(line.from != "—")
                            Image(systemName: "arrow.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            Text(line.to).fontWeight(.medium)
                            Spacer(minLength: 0)
                        }
                        .font(.caption)
                        .lineLimit(2)
                    }
                }
                .padding(.leading, 32)
                .padding(.vertical, 2)
            }
        }
        .padding(.vertical, 3)
        .help(hasDiff ? "Show what changed" : "")
    }
}
