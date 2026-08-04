//
//  ExportSheet.swift
//  myDeviceRecords
//

import SwiftUI

struct ExportSheet: View {
    @Environment(InventoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var format: ExportFormat = .csv
    @State private var scope: ExportScope = .currentView
    @State private var exportURL: URL?
    @State private var error: String?
    @State private var savedMessage: String?

    private var devices: [Device] { Exporter.devices(for: scope, store: store) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    formatPicker
                    scopePicker
                    preview
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.red.opacity(0.1), in: .rect(cornerRadius: 12, style: .continuous))
                    }
                    if let savedMessage {
                        Label(savedMessage, systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.green.opacity(0.1), in: .rect(cornerRadius: 12, style: .continuous))
                    }
                    actionButton
                }
                .padding(20)
            }
            .ambientBackground()
            .navigationTitle("Export")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onChange(of: format) { _, _ in reset() }
            .onChange(of: scope) { _, _ in reset() }
        }
    }

    // MARK: - Pickers

    private var formatPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Format", symbol: "doc")
            ForEach(ExportFormat.allCases) { option in
                optionRow(
                    title: option.displayName,
                    detail: option.detail,
                    symbol: option.symbol,
                    isOn: format == option
                ) { format = option }
            }
        }
    }

    private var scopePicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Records", symbol: "tray.full")
            ForEach(ExportScope.allCases) { option in
                optionRow(
                    title: option.displayName,
                    detail: option.detail,
                    symbol: option.symbol,
                    count: Exporter.devices(for: option, store: store).count,
                    isOn: scope == option
                ) { scope = option }
            }
        }
    }

    private func optionRow(
        title: String,
        detail: String,
        symbol: String,
        count: Int? = nil,
        isOn: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isOn ? .white : Theme.accent)
                    .frame(width: 34, height: 34)
                    .background(
                        isOn ? AnyShapeStyle(Theme.brandGradient) : AnyShapeStyle(Theme.accent.opacity(0.12)),
                        in: .rect(cornerRadius: 10, style: .continuous)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(title).font(.subheadline.weight(.semibold))
                        if let count {
                            Text("\(count)")
                                .font(.caption2.weight(.bold))
                                .monospacedDigit()
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Theme.accent.opacity(0.14), in: .capsule)
                                .foregroundStyle(Theme.accent)
                        }
                    }
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 0)

                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isOn ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.tertiary))
            }
            .padding(12)
            .contentShape(.rect)
            .background(.background.secondary, in: .rect(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isOn ? Theme.accent.opacity(0.5) : .clear, lineWidth: 1.5)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Preview

    private var preview: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(
                title: "Preview",
                subtitle: "\(devices.count) record\(devices.count == 1 ? "" : "s") · \(Exporter.filename(format: format, scope: scope))",
                symbol: "eye"
            )
            ScrollView(.horizontal) {
                Text(snippet)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .padding(10)
            }
            .frame(maxHeight: 130)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.tertiary, in: .rect(cornerRadius: 12, style: .continuous))
        }
    }

    /// First few lines only — rendering a 500-record export into a Text view
    /// would cost more than the export itself.
    private var snippet: String {
        guard !devices.isEmpty else { return "No records in this selection." }
        let sample = Array(devices.prefix(4))
        guard let data = try? Exporter.data(sample, format: format, index: store.index),
              let text = String(data: data, encoding: .utf8) else { return "—" }
        return text.split(separator: "\n").prefix(12).joined(separator: "\n")
    }

    // MARK: - Action

    @ViewBuilder
    private var actionButton: some View {
        #if os(macOS)
        Button { save() } label: { exportLabel("Save…") }
            .buttonStyle(.plain)
            .disabled(devices.isEmpty)
        #else
        if let exportURL {
            ShareLink(item: exportURL) { exportLabel("Share \(format.displayName)") }
                .buttonStyle(.plain)
        } else {
            Button { prepare() } label: { exportLabel("Prepare \(format.displayName)") }
                .buttonStyle(.plain)
                .disabled(devices.isEmpty)
        }
        #endif
    }

    private func exportLabel(_ title: String) -> some View {
        Label(title, systemImage: "square.and.arrow.up")
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 15)
            .background(
                devices.isEmpty ? AnyShapeStyle(Color.gray.opacity(0.4)) : AnyShapeStyle(Theme.brandGradient),
                in: .capsule
            )
    }

    private func reset() {
        exportURL = nil
        error = nil
        savedMessage = nil
    }

    private func prepare() {
        do {
            let data = try Exporter.data(devices, format: format, index: store.index)
            exportURL = try Exporter.writeTemporary(
                data, filename: Exporter.filename(format: format, scope: scope)
            )
            error = nil
        } catch {
            self.error = "Couldn't build the export: \(error.localizedDescription)"
        }
    }

    private func save() {
        #if os(macOS)
        do {
            let data = try Exporter.data(devices, format: format, index: store.index)
            let name = Exporter.filename(format: format, scope: scope)
            if Exporter.presentSavePanel(data: data, filename: name) {
                savedMessage = "Saved \(devices.count) record\(devices.count == 1 ? "" : "s") to \(name)."
                error = nil
            }
        } catch {
            self.error = "Couldn't build the export: \(error.localizedDescription)"
        }
        #endif
    }
}
