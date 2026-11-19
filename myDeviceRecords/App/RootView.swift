//
//  RootView.swift
//  myDeviceRecords
//

import SwiftUI

enum AppTab: Hashable {
    case dashboard, inventory, tracking, imeiCheck, health
}

struct RootView: View {
    @State private var auth = AuthStore()
    @State private var store = InventoryStore()
    @State private var showingSettings = false

    var body: some View {
        Group {
            switch auth.phase {
            case .restoring:
                SplashView()
            case .signedOut:
                LoginView().transition(.opacity)
            case .mustChangePassword:
                // Nothing else is reachable until the password is replaced.
                ChangePasswordView(isForced: true).transition(.opacity)
            case .signedIn:
                MainTabs().transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.3), value: auth.phase)
        .environment(auth)
        .environment(store)
        .environment(\.showServerSettings, { showingSettings = true })
        .sheet(isPresented: $showingSettings) {
            ServerSettingsView().macSheetFrame(minWidth: 460, minHeight: 420)
        }
        .task { await auth.restore() }
        .onChange(of: auth.phase) { _, phase in
            switch phase {
            case .signedOut:
                // Signing out must not leave one account's inventory visible
                // to whoever signs in next.
                store.reset()
            case .signedIn:
                Task { await store.load() }
            default:
                break
            }
        }
    }
}

private struct SplashView: View {
    var body: some View {
        ZStack {
            Color.groupedBackground.ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "shippingbox.fill")
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 74, height: 74)
                    .background(Theme.brandGradient, in: .rect(cornerRadius: 22, style: .continuous))
                ProgressView()
            }
        }
    }
}

private struct MainTabs: View {
    @State private var tab: AppTab = .dashboard
    @State private var showingAddSheet = false
    @State private var showingAccount = false

    var body: some View {
        TabView(selection: $tab) {
            Tab("Overview", systemImage: "square.grid.2x2.fill", value: AppTab.dashboard) {
                DashboardView(tab: $tab)
            }
            Tab("Inventory", systemImage: "tray.full.fill", value: AppTab.inventory) {
                InventoryView(showingAddSheet: $showingAddSheet)
            }
            Tab("Tracking", systemImage: "pin.fill", value: AppTab.tracking) {
                TrackingView()
            }
            // Any IMEI or serial, in the inventory or not, plus every stored
            // report — the web's /imei-check page. The per-unit sheet on the
            // device page stays for checks run from a record.
            Tab("IMEI Check", systemImage: "checkmark.shield.fill", value: AppTab.imeiCheck) {
                IMEICheckView()
            }
            Tab("Health", systemImage: "heart.text.square.fill", value: AppTab.health) {
                InsightsView(tab: $tab)
            }
        }
        .tint(Theme.accent)
        .environment(\.showAccount, { showingAccount = true })
        .sheet(isPresented: $showingAddSheet) {
            DeviceFormView(mode: .create).macSheetFrame()
        }
        .sheet(isPresented: $showingAccount) {
            AccountView().macSheetFrame()
        }
    }
}

// MARK: - Environment hooks

private struct ShowServerSettingsKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

private struct ShowAccountKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

extension EnvironmentValues {
    /// Opens the server settings sheet owned by RootView.
    var showServerSettings: () -> Void {
        get { self[ShowServerSettingsKey.self] }
        set { self[ShowServerSettingsKey.self] = newValue }
    }

    /// Opens the account sheet owned by MainTabs.
    var showAccount: () -> Void {
        get { self[ShowAccountKey.self] }
        set { self[ShowAccountKey.self] = newValue }
    }
}
