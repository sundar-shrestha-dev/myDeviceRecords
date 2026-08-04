//
//  SyncBanner.swift
//  myDeviceRecords
//

import SwiftUI

/// Shown when the app is working from cached data or a write failed.
/// Stays silent while everything is healthy.
struct SyncBanner: View {
    @Environment(InventoryStore.self) private var store

    var body: some View {
        Group {
            if let message = store.lastError {
                banner(
                    text: message,
                    symbol: "exclamationmark.triangle.fill",
                    tint: .red,
                    action: ("Dismiss", { store.clearError() })
                )
            } else if case .failed(let message, let usingCache) = store.sync {
                banner(
                    text: usingCache ? "Showing cached data — \(message)" : message,
                    symbol: usingCache ? "wifi.slash" : "exclamationmark.icloud.fill",
                    tint: .orange,
                    action: ("Retry", { Task { await store.refresh() } })
                )
            }
        }
        .animation(.snappy(duration: 0.3), value: store.lastError)
    }

    private func banner(
        text: String,
        symbol: String,
        tint: Color,
        action: (title: String, run: () -> Void)
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)

            Text(text)
                .font(.caption)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            Button(action.title, action: action.run)
                .font(.caption.weight(.semibold))
                .buttonStyle(.plain)
                .foregroundStyle(tint)
        }
        .padding(12)
        .background(tint.opacity(0.12), in: .rect(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(tint.opacity(0.3), lineWidth: 1)
        }
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

/// Compact "last synced" line for the bottom of scrolling screens.
struct SyncFooter: View {
    @Environment(InventoryStore.self) private var store

    var body: some View {
        Group {
            switch store.sync {
            case .loading:
                Label("Syncing…", systemImage: "arrow.triangle.2.circlepath")
            case .synced(let date):
                Label(
                    "Synced \(date.formatted(date: .omitted, time: .shortened))",
                    systemImage: "checkmark.icloud"
                )
            case .failed:
                Label("Offline — cached data", systemImage: "wifi.slash")
            case .idle:
                EmptyView()
            }
        }
        .font(.caption2)
        .foregroundStyle(.tertiary)
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }
}

// MARK: - Settings

/// Lets the same build point at production or a local server.
struct ServerSettingsView: View {
    @Environment(InventoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var baseURL = APIConfig.baseURL
    @State private var probe: String?
    @State private var probing = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://example.up.railway.app", text: $baseURL)
                        .noAutocapitalization()
                        .autocorrectionDisabled()
                        .urlKeyboard()
                        .font(.system(.footnote, design: .monospaced))
                } header: {
                    Text("Server")
                } footer: {
                    Text("Leave as the default to use production. Point this at a local server for development.")
                }

                Section {
                    Button {
                        Task { await testConnection() }
                    } label: {
                        HStack {
                            Text("Test Connection")
                            Spacer()
                            if probing { ProgressView() }
                        }
                    }
                    .disabled(probing)

                    if let probe {
                        Text(probe)
                            .font(.caption)
                            .foregroundStyle(probe.hasPrefix("✓") ? .green : .red)
                    }
                }

                Section {
                    Button("Reset to Default Server") {
                        baseURL = APIConfig.defaultBaseURL
                    }
                    .disabled(baseURL == APIConfig.defaultBaseURL)
                }
            }
            .navigationTitle("Settings")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        APIConfig.baseURL = baseURL
                        Task { await store.refresh() }
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
    }

    private func testConnection() async {
        probing = true
        defer { probing = false }

        // Probe whatever is currently typed, not the saved value.
        let saved = APIConfig.baseURL
        APIConfig.baseURL = baseURL
        defer { APIConfig.baseURL = saved }

        do {
            let health = try await InventoryAPI.health()
            probe = "✓ Reachable — status \(health.status), database \(health.database)"
        } catch {
            probe = "✗ \((error as? APIError)?.errorDescription ?? error.localizedDescription)"
        }
    }
}
