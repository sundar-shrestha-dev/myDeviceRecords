//
//  AdminUsersView.swift
//  myDeviceRecords
//
//  Admin-only: manage accounts and review the access log.
//

import SwiftUI

struct AdminUsersView: View {
    @Environment(AuthStore.self) private var auth
    @Environment(\.dismiss) private var dismiss

    @State private var users: [AccountProfile] = []
    @State private var activity: [ActivityEntry] = []
    @State private var tab = 0
    @State private var loading = true
    @State private var error: String?
    @State private var showingCreate = false
    @State private var resetTarget: AccountProfile?
    @State private var deleteTarget: AccountProfile?
    @State private var onlyFailures = false

    var body: some View {
        NavigationStack {
            Group {
                if loading {
                    ProgressView("Loading…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    content
                }
            }
            .ambientBackground()
            .navigationTitle(tab == 0 ? "Users" : "Access Log")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                if tab == 0 {
                    ToolbarItem(placement: .primaryAction) {
                        Button { showingCreate = true } label: { Image(systemName: "person.badge.plus") }
                    }
                }
            }
            .safeAreaInset(edge: .top) {
                Picker("", selection: $tab) {
                    Text("Users").tag(0)
                    Text("Access Log").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .background(.bar)
            }
            .sheet(isPresented: $showingCreate) {
                CreateUserView { await reload() }
            }
            .sheet(item: $resetTarget) { user in
                ResetPasswordView(user: user) { await reload() }
            }
            .confirmationDialog(
                "Delete account?",
                isPresented: .init(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
                titleVisibility: .visible,
                presenting: deleteTarget
            ) { user in
                Button("Delete \(user.username)", role: .destructive) {
                    Task { await perform { try await AuthAPI.deleteUser(user) } }
                }
            } message: { user in
                Text("This permanently removes @\(user.username) and ends their sessions.")
            }
            .task { await reload() }
        }
    }

    @ViewBuilder
    private var content: some View {
        ScrollView {
            VStack(spacing: 12) {
                if let error {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Color.red.opacity(0.1), in: .rect(cornerRadius: 12, style: .continuous))
                }

                if tab == 0 {
                    ForEach(users) { user in userCard(user) }
                } else {
                    Toggle("Failures only", isOn: $onlyFailures)
                        .font(.subheadline)
                        .tint(.orange)
                        .cardSurface(cornerRadius: 14, padding: 12)
                        .onChange(of: onlyFailures) { _, _ in Task { await reload() } }

                    ForEach(activity) { entry in activityRow(entry) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .refreshable { await reload() }
    }

    // MARK: - User card

    private func userCard(_ user: AccountProfile) -> some View {
        let isSelf = user.username == auth.username

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: user.role.symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(
                        Theme.gradient(user.role.isAdmin ? .purple : Theme.accent),
                        in: .rect(cornerRadius: 11, style: .continuous)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(user.displayName).font(.subheadline.weight(.semibold))
                        if isSelf {
                            Text("you")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    Text("@\(user.username)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)

                VStack(alignment: .trailing, spacing: 4) {
                    Badge(
                        text: user.role.isAdmin ? "Admin" : "User",
                        tint: user.role.isAdmin ? .purple : Theme.accent,
                        filled: true
                    )
                    if !user.isActive {
                        Badge(text: "Disabled", symbol: "nosign", tint: .red)
                    } else if user.mustChangePassword {
                        Badge(text: "Must reset", symbol: "key", tint: .orange)
                    }
                }
            }

            if let last = user.lastLoginAt {
                Text("Last signed in \(last.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            } else {
                Text("Never signed in").font(.caption2).foregroundStyle(.tertiary)
            }

            Divider()

            HStack(spacing: 8) {
                actionButton("Reset", symbol: "key.fill", tint: Theme.accent) {
                    resetTarget = user
                }
                actionButton(
                    user.role.isAdmin ? "Make User" : "Make Admin",
                    symbol: "arrow.up.arrow.down",
                    tint: .purple
                ) {
                    Task {
                        await perform {
                            _ = try await AuthAPI.updateUser(
                                user, role: user.role.isAdmin ? .user : .admin
                            )
                        }
                    }
                }
                .disabled(isSelf)

                actionButton(
                    user.isActive ? "Disable" : "Enable",
                    symbol: user.isActive ? "nosign" : "checkmark.circle",
                    tint: user.isActive ? .orange : .green
                ) {
                    Task {
                        await perform { _ = try await AuthAPI.updateUser(user, isActive: !user.isActive) }
                    }
                }
                .disabled(isSelf)

                actionButton("Delete", symbol: "trash", tint: .red) {
                    deleteTarget = user
                }
                .disabled(isSelf)
            }
            .opacity(isSelf ? 0.55 : 1)
        }
        .cardSurface(padding: 16)
    }

    private func actionButton(
        _ title: String,
        symbol: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.caption)
                Text(title).font(.caption2.weight(.medium))
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(tint.opacity(0.12), in: .rect(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Activity row

    private func activityRow(_ entry: ActivityEntry) -> some View {
        HStack(spacing: 10) {
            Image(systemName: entry.symbol)
                .font(.footnote)
                .foregroundStyle(entry.succeeded ? .green : .red)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(entry.title).font(.caption.weight(.semibold))
                    Text("@\(entry.username.isEmpty ? "unknown" : entry.username)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if !entry.detail.isEmpty {
                    Text(entry.detail).font(.caption2).foregroundStyle(.secondary)
                }
                if !entry.ipAddress.isEmpty {
                    Text(entry.ipAddress).font(.caption2.monospaced()).foregroundStyle(.tertiary)
                }
            }

            Spacer(minLength: 4)

            Text(entry.createdAt.formatted(date: .abbreviated, time: .shortened))
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: .rect(cornerRadius: 14, style: .continuous))
    }

    // MARK: - Data

    private func reload() async {
        error = nil
        do {
            async let fetchedUsers = AuthAPI.listUsers()
            async let fetchedActivity = AuthAPI.activity(limit: 120, onlyFailures: onlyFailures)
            users = try await fetchedUsers
            activity = try await fetchedActivity
        } catch {
            self.error = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
        loading = false
    }

    private func perform(_ work: () async throws -> Void) async {
        do {
            try await work()
            await reload()
        } catch {
            self.error = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }
}

// MARK: - Create user

struct CreateUserView: View {
    @Environment(\.dismiss) private var dismiss
    let onDone: () async -> Void

    @State private var username = ""
    @State private var fullName = ""
    @State private var password = ""
    @State private var role: UserRole = .user
    @State private var mustChange = true
    @State private var working = false
    @State private var error: String?

    private var canSubmit: Bool {
        username.count >= 3 && password.count >= 10
            && password.contains(where: \.isLetter) && password.contains(where: \.isNumber)
            && !password.lowercased().contains(username.lowercased())
            && !working
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Account") {
                    TextField("username", text: $username)
                        .noAutocapitalization()
                        .autocorrectionDisabled()
                    TextField("Full name (optional)", text: $fullName)
                }

                Section {
                    Picker("Role", selection: $role) {
                        Text("Standard User").tag(UserRole.user)
                        Text("Administrator").tag(UserRole.admin)
                    }
                } footer: {
                    Text(role.isAdmin
                         ? "Administrators can manage users, delete inventory, and import CSVs."
                         : "Standard users can view and edit inventory, but not delete it or manage accounts.")
                }

                Section {
                    SecureField("Temporary password", text: $password)
                        .noAutocapitalization()
                        .autocorrectionDisabled()
                    Toggle("Require change at first sign-in", isOn: $mustChange)
                } header: {
                    Text("Password")
                } footer: {
                    Text("At least 10 characters, with a letter and a digit, and must not contain the username.")
                }

                if let error {
                    Section { Text(error).font(.caption).foregroundStyle(.red) }
                }
            }
            .navigationTitle("New User")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") { Task { await create() } }
                        .fontWeight(.semibold)
                        .disabled(!canSubmit)
                }
            }
        }
    }

    private func create() async {
        working = true
        defer { working = false }
        do {
            _ = try await AuthAPI.createUser(
                username: username.lowercased(),
                password: password,
                fullName: fullName,
                role: role,
                mustChangePassword: mustChange
            )
            await onDone()
            dismiss()
        } catch {
            self.error = (error as? APIError)?.errorDescription ?? error.localizedDescription
        }
    }
}

// MARK: - Admin password reset

struct ResetPasswordView: View {
    @Environment(\.dismiss) private var dismiss
    let user: AccountProfile
    let onDone: () async -> Void

    @State private var password = ""
    @State private var working = false
    @State private var error: String?

    private var canSubmit: Bool {
        password.count >= 10 && password.contains(where: \.isLetter)
            && password.contains(where: \.isNumber)
            && !password.lowercased().contains(user.username.lowercased())
            && !working
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("New temporary password", text: $password)
                        .noAutocapitalization()
                        .autocorrectionDisabled()
                } header: {
                    Text("Reset password for @\(user.username)")
                } footer: {
                    Text("They'll be required to choose a new password at next sign-in, and all their current sessions end immediately.")
                }

                if let error {
                    Section { Text(error).font(.caption).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Reset Password")
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Reset") {
                        Task {
                            working = true
                            defer { working = false }
                            do {
                                try await AuthAPI.resetPassword(user, newPassword: password)
                                await onDone()
                                dismiss()
                            } catch {
                                self.error = (error as? APIError)?.errorDescription ?? error.localizedDescription
                            }
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSubmit)
                }
            }
        }
    }
}
