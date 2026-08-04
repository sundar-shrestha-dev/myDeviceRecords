//
//  LoginView.swift
//  myDeviceRecords
//

import SwiftUI

struct LoginView: View {
    @Environment(AuthStore.self) private var auth
    @Environment(\.showServerSettings) private var showServerSettings

    @State private var username = ""
    @State private var password = ""
    @State private var showPassword = false
    @FocusState private var focus: Field?

    private enum Field { case username, password }

    private var canSubmit: Bool {
        !username.trimmingCharacters(in: .whitespaces).isEmpty
            && !password.isEmpty
            && !auth.isWorking
    }

    var body: some View {
        ZStack {
            backdrop

            ScrollView {
                VStack(spacing: 22) {
                    Spacer(minLength: 40)
                    brand
                    card
                    Spacer(minLength: 20)
                    footer
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
            .dismissKeyboardOnScroll()
        }
        .onSubmit(submit)
    }

    private var backdrop: some View {
        ZStack {
            Color.groupedBackground
            RadialGradient(
                colors: [Theme.accent.opacity(0.35), .clear],
                center: .init(x: 0.15, y: 0.05), startRadius: 0, endRadius: 520
            )
            RadialGradient(
                colors: [Theme.accentSecondary.opacity(0.3), .clear],
                center: .init(x: 0.95, y: 0.25), startRadius: 0, endRadius: 480
            )
        }
        .ignoresSafeArea()
    }

    private var brand: some View {
        VStack(spacing: 12) {
            Image(systemName: "shippingbox.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 76, height: 76)
                .background(Theme.brandGradient, in: .rect(cornerRadius: 22, style: .continuous))
                .shadow(color: Theme.accent.opacity(0.4), radius: 16, y: 8)

            Text("Device Records")
                .font(.system(size: 30, weight: .bold, design: .rounded))
            Text("Device inventory")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var card: some View {
        VStack(spacing: 16) {
            field(
                title: "Username",
                symbol: "person.fill",
                text: $username,
                field: .username,
                submitLabel: .next
            ) {
                TextField("username", text: $username)
                    .noAutocapitalization()
                    .autocorrectionDisabled()
                    .textContentType(.username)
                    .focused($focus, equals: .username)
                    .submitLabel(.next)
            }

            field(
                title: "Password",
                symbol: "lock.fill",
                text: $password,
                field: .password,
                submitLabel: .go
            ) {
                HStack {
                    Group {
                        if showPassword {
                            TextField("password", text: $password)
                        } else {
                            SecureField("password", text: $password)
                        }
                    }
                    .noAutocapitalization()
                    .autocorrectionDisabled()
                    .textContentType(.password)
                    .focused($focus, equals: .password)
                    .submitLabel(.go)

                    Button {
                        showPassword.toggle()
                    } label: {
                        Image(systemName: showPassword ? "eye.slash" : "eye")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            if let message = auth.errorMessage {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                    Text(message)
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.red)
                .padding(10)
                .background(Color.red.opacity(0.1), in: .rect(cornerRadius: 12, style: .continuous))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Button(action: submit) {
                HStack(spacing: 8) {
                    if auth.isWorking {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "arrow.right.circle.fill")
                    }
                    Text(auth.isWorking ? "Signing in…" : "Sign In")
                }
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(
                    canSubmit ? AnyShapeStyle(Theme.brandGradient) : AnyShapeStyle(Color.gray.opacity(0.4)),
                    in: .capsule
                )
            }
            .buttonStyle(.plain)
            .disabled(!canSubmit)
            .animation(.snappy(duration: 0.2), value: canSubmit)
        }
        .cardSurface(cornerRadius: 26, padding: 20)
        .animation(.snappy(duration: 0.25), value: auth.errorMessage)
    }

    private func field<Content: View>(
        title: String,
        symbol: String,
        text: Binding<String>,
        field: Field,
        submitLabel: SubmitLabel,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            content()
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(.background.tertiary, in: .rect(cornerRadius: 14, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(
                            focus == field ? Theme.accent.opacity(0.7) : .primary.opacity(0.08),
                            lineWidth: focus == field ? 1.5 : 1
                        )
                }
        }
    }

    private var footer: some View {
        VStack(spacing: 10) {
            Button {
                showServerSettings()
            } label: {
                Label(
                    APIConfig.isUsingDefaultServer ? "Server settings" : "Custom server",
                    systemImage: "gearshape"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)

            if !APIConfig.isUsingDefaultServer {
                Text(APIConfig.baseURL)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .padding(.bottom, 20)
    }

    private func submit() {
        guard canSubmit else {
            if focus == .username { focus = .password }
            return
        }
        focus = nil
        Task {
            _ = await auth.signIn(
                username: username.trimmingCharacters(in: .whitespaces).lowercased(),
                password: password
            )
            if auth.phase != .signedOut { password = "" }
        }
    }
}
