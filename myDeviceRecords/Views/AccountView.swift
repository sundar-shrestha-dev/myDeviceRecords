//
//  AccountView.swift
//  myDeviceRecords
//
//  Profile, password change, and recent sign-in history.
//

import SwiftUI

struct AccountView: View {
    @Environment(AuthStore.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @Environment(\.showServerSettings) private var showServerSettings

    @State private var activity: [ActivityEntry] = []
    @State private var showingPasswordSheet = false
    @State private var showingAdmin = false
    @State private var confirmSignOut = false
    @State private var route: Route?
    /// The API's version, for the version card; nil until it answers.
    @State private var apiVersion: APIVersionInfo?

    private enum Route: Hashable { case activity, trash, releases, deviceModels, photoCredits }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    identityCard
                    if auth.isAdmin { adminCard }
                    actionsCard
                    versionCard
                    Button("Device Photo Credits") { route = .photoCredits }.font(.footnote)
                    activityCard
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 28)
            }
            .scrollIndicators(.hidden)
            .ambientBackground()
            .navigationTitle("Account")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showingPasswordSheet) {
                ChangePasswordView(isForced: false)
            }
            .sheet(isPresented: $showingAdmin) {
                AdminUsersView()
            }
            .navigationDestination(item: $route) { route in
                switch route {
                case .activity: ActivityView()
                case .trash: TrashView()
                case .releases: ReleasesView()
                case .deviceModels: DeviceModelsView()
                case .photoCredits: DevicePhotoCreditsView()
                }
            }
            .navigationDestination(for: Device.self) { DeviceDetailView(device: $0) }
            .confirmationDialog("Sign out?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) {
                    Task { await auth.signOut() }
                }
            } message: {
                Text("Cached inventory stays on this device until someone signs in again.")
            }
            .task { await loadActivity() }
            .task { apiVersion = try? await MetaAPI.version() }
        }
    }

    // MARK: - Identity

    private var identityCard: some View {
        VStack(spacing: 12) {
            Text(initials)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 76, height: 76)
                .background(Theme.brandGradient, in: .circle)
                .shadow(color: Theme.accent.opacity(0.35), radius: 12, y: 6)

            VStack(spacing: 3) {
                Text(auth.account?.displayName ?? "—")
                    .font(.title3.weight(.semibold))
                Text("@\(auth.username)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Badge(
                text: auth.account?.role.displayName ?? "",
                symbol: auth.account?.role.symbol,
                tint: auth.isAdmin ? .purple : Theme.accent,
                filled: true
            )

            if let last = auth.account?.lastLoginAt {
                Text("Last signed in \(last.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity)
        .cardSurface(cornerRadius: 26, padding: 20)
    }

    private var initials: String {
        let name = auth.account?.displayName ?? auth.username
        let parts = name.split(separator: " ").prefix(2)
        let letters = parts.compactMap(\.first).map(String.init).joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }

    // MARK: - Admin

    private var adminCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "Administration",
                subtitle: "Manage accounts, review activity and releases",
                symbol: "key.fill",
                tint: .purple
            )
            linkRow("Users & Access Log", symbol: "person.2.fill") { showingAdmin = true }
            Divider().padding(.vertical, 2)
            linkRow("Recently Deleted", symbol: "trash.fill") { route = .trash }
            Divider().padding(.vertical, 2)
            linkRow("Releases", symbol: "shippingbox.fill") { route = .releases }
            Divider().padding(.vertical, 2)
            linkRow("Device Models", symbol: "iphone.gen3") { route = .deviceModels }
        }
        .cardSurface(padding: 18)
    }

    private func linkRow(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: symbol)
                    .font(.subheadline.weight(.medium))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Actions

    private var actionsCard: some View {
        VStack(spacing: 0) {
            row("Activity Log", symbol: "clock.arrow.circlepath", tint: .indigo) {
                route = .activity
            }
            Divider().padding(.vertical, 4)
            row("Change Password", symbol: "key.horizontal.fill", tint: Theme.accent) {
                showingPasswordSheet = true
            }
            Divider().padding(.vertical, 4)
            row("Server Settings", symbol: "gearshape.fill", tint: .gray) {
                dismiss()
                showServerSettings()
            }
            Divider().padding(.vertical, 4)
            row("Sign Out", symbol: "rectangle.portrait.and.arrow.right", tint: .red) {
                confirmSignOut = true
            }
        }
        .cardSurface(padding: 16)
    }

    private func row(
        _ title: String,
        symbol: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Theme.gradient(tint), in: .rect(cornerRadius: 8, style: .continuous))
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(tint == .red ? .red : .primary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.vertical, 6)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Version

    /// Which build is running here and on the server — the first question
    /// when something behaves differently on two devices.
    private var versionCard: some View {
        VStack(spacing: 8) {
            versionRow("App", AppVersion.label)
            Divider()
            versionRow("API", apiVersion?.label ?? "…")
        }
        .cardSurface(padding: 16)
    }

    private func versionRow(_ title: String, _ version: String) -> some View {
        HStack {
            Text(title).font(.subheadline.weight(.medium))
            Spacer()
            Text(version)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
    }

    // MARK: - Activity

    private var activityCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "Recent Activity",
                subtitle: "Sign-ins on your account",
                symbol: "clock.arrow.circlepath"
            )

            if activity.isEmpty {
                Text("No recorded activity yet.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(activity.prefix(12)) { entry in
                    HStack(spacing: 10) {
                        Image(systemName: entry.symbol)
                            .font(.caption)
                            .foregroundStyle(entry.succeeded ? .green : .red)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(entry.title).font(.caption.weight(.medium))
                            if !entry.detail.isEmpty {
                                Text(entry.detail)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 4)
                        Text(entry.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 3)
                }
            }
        }
        .cardSurface(padding: 18)
    }

    private func loadActivity() async {
        activity = (try? await AuthAPI.myActivity()) ?? []
    }
}

// MARK: - Change password

struct ChangePasswordView: View {
    @Environment(AuthStore.self) private var auth
    @Environment(\.dismiss) private var dismiss

    /// When the server set must_change_password, this can't be cancelled.
    let isForced: Bool

    @State private var current = ""
    @State private var new = ""
    @State private var confirm = ""

    private var problems: [String] {
        var found: [String] = []
        if new.count < 10 { found.append("At least 10 characters") }
        if !new.contains(where: \.isLetter) { found.append("At least one letter") }
        if !new.contains(where: \.isNumber) { found.append("At least one digit") }
        if !auth.username.isEmpty, new.lowercased().contains(auth.username.lowercased()) {
            found.append("Must not contain your username")
        }
        return found
    }

    private var canSubmit: Bool {
        !current.isEmpty && problems.isEmpty && new == confirm && !auth.isWorking
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if isForced {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "exclamationmark.shield.fill")
                                .foregroundStyle(.orange)
                            Text("Your administrator requires you to set a new password before continuing.")
                                .font(.caption)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(12)
                        .background(Color.orange.opacity(0.12), in: .rect(cornerRadius: 14, style: .continuous))
                    }

                    VStack(spacing: 12) {
                        secureField("Current password", text: $current)
                        Divider()
                        secureField("New password", text: $new)
                        secureField("Confirm new password", text: $confirm)
                    }
                    .cardSurface(padding: 16)

                    requirements

                    if let message = auth.errorMessage {
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                            .background(Color.red.opacity(0.1), in: .rect(cornerRadius: 12, style: .continuous))
                    }

                    Button {
                        Task {
                            if await auth.changePassword(current: current, new: new) { dismiss() }
                        }
                    } label: {
                        HStack {
                            if auth.isWorking { ProgressView().tint(.white) }
                            Text("Update Password")
                        }
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            canSubmit ? AnyShapeStyle(Theme.brandGradient) : AnyShapeStyle(Color.gray.opacity(0.4)),
                            in: .capsule
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSubmit)
                }
                .padding(16)
            }
            .ambientBackground()
            .navigationTitle("Change Password")
            .inlineNavigationTitle()
            .interactiveDismissDisabled(isForced)
            .toolbar {
                if !isForced {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                } else {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Sign Out") { Task { await auth.signOut() } }
                            .foregroundStyle(.red)
                    }
                }
            }
        }
    }

    private func secureField(_ title: String, text: Binding<String>) -> some View {
        SecureField(title, text: text)
            .textContentType(.newPassword)
            .noAutocapitalization()
            .autocorrectionDisabled()
            .padding(.vertical, 4)
    }

    private var requirements: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(
                [
                    ("At least 10 characters", new.count >= 10),
                    ("At least one letter", new.contains(where: \.isLetter)),
                    ("At least one digit", new.contains(where: \.isNumber)),
                    ("Passwords match", !new.isEmpty && new == confirm),
                ],
                id: \.0
            ) { requirement, met in
                HStack(spacing: 8) {
                    Image(systemName: met ? "checkmark.circle.fill" : "circle")
                        .font(.caption)
                        .foregroundStyle(met ? .green : .secondary)
                    Text(requirement)
                        .font(.caption)
                        .foregroundStyle(met ? .primary : .secondary)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: .rect(cornerRadius: 14, style: .continuous))
        .animation(.snappy(duration: 0.2), value: new)
        .animation(.snappy(duration: 0.2), value: confirm)
    }
}
