//
//  ReleasesView.swift
//  myDeviceRecords
//
//  Account → Releases (admins): what is deployed right now, and what changed
//  in each version of this app and of the API.
//
//  The app knows its own build; the API reports its own and every app build —
//  iOS, macOS and web — that has called it since it last started, which is how
//  this screen can say which web build is live.
//

import SwiftUI

struct ReleasesView: View {
    private enum Component: String, CaseIterable, Identifiable {
        case app, api
        var id: String { rawValue }
        var title: String {
            switch self {
            case .app: "This App"
            case .api: "API"
            }
        }
    }

    @State private var payload: APIReleases?
    /// An API deployed before release notes existed: its version, and nothing more.
    @State private var olderAPI: APIVersionInfo?
    @State private var error: String?
    @State private var isLoading = false
    @State private var component: Component = .app

    private var webBuild: ClientSighting? { newest(on: "web") }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                deployedCard
                if let payload, !payload.clients.isEmpty { buildsCard(payload.clients) }
                notesCard
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
        .scrollIndicators(.hidden)
        .ambientBackground()
        .navigationTitle("Releases")
        .inlineNavigationTitle()
        .refreshable { await load() }
        .task { await load() }
    }

    // MARK: Deployed

    private var deployedCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(
                title: "Running Now",
                subtitle: "The newest build of each part",
                symbol: "shippingbox.fill"
            )
            deployedRow(
                "This App",
                symbol: "iphone",
                version: AppVersion.label,
                detail: AppVersion.platform == "macos" ? "macOS" : "iOS"
            )
            Divider()
            deployedRow(
                "API",
                symbol: "server.rack",
                version: payload?.api.label ?? olderAPI?.label ?? (isLoading ? "…" : "Unavailable"),
                detail: payload?.api.startedAt.map { "Deployed \($0.formatted(.relative(presentation: .named)))" }
                    ?? (olderAPI == nil ? nil : "Older release — deploy time unknown")
            )
            Divider()
            deployedRow(
                "Web App",
                symbol: "globe",
                version: webBuild?.version ?? "—",
                detail: webBuild.map { "Last seen \($0.lastSeen.formatted(.relative(presentation: .named)))" }
                    ?? (payload == nil ? nil : "Not seen since the API's last deploy")
            )
            if let olderAPI {
                Label(
                    "The API is still on \(olderAPI.version), which can't report release notes or the builds in use. Deploy API 1.2.0 or later to see them.",
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption)
                .foregroundStyle(.orange)
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .cardSurface(padding: 18)
    }

    private func deployedRow(_ title: String, symbol: String, version: String, detail: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.medium))
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Text(version)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .textSelection(.enabled)
        }
    }

    private func buildsCard(_ clients: [ClientSighting]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(
                title: "Builds In Use",
                subtitle: "Every app build that has called the API since its last deploy",
                symbol: "antenna.radiowaves.left.and.right"
            )
            ForEach(clients) { client in
                HStack(spacing: 8) {
                    Badge(text: client.platformName, tint: .secondary)
                    Text(client.version)
                        .font(.caption.monospacedDigit())
                        .lineLimit(1)
                    if client.platform == AppVersion.platform, client.version == AppVersion.label {
                        Badge(text: "This device", tint: Theme.accent)
                    }
                    Spacer(minLength: 4)
                    Text(client.lastSeen.formatted(.relative(presentation: .named)))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .cardSurface(padding: 18)
    }

    // MARK: Notes

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Release Notes", symbol: "list.bullet.rectangle.fill")
            Picker("Release notes for", selection: $component) {
                ForEach(Component.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch component {
            case .app:
                notes(ReleaseNote.app, running: AppVersion.releaseLine(of: AppVersion.marketing))
            case .api:
                if let payload {
                    notes(payload.releases, running: payload.api.version)
                } else if isLoading {
                    ProgressView().frame(maxWidth: .infinity).padding()
                } else {
                    Text(olderAPI.map { "API \($0.version) doesn't publish release notes; they start with 1.2.0." }
                         ?? "The API's release notes couldn't be loaded.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .cardSurface(padding: 18)
    }

    private func notes(_ releases: [ReleaseNote], running: String) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(releases) { release in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(release.version)
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                        if release.version == running {
                            Badge(text: "Running", tint: Theme.accent)
                        }
                        Spacer(minLength: 4)
                        Text(release.displayDate)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Text(release.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(Array(release.changes.enumerated()), id: \.offset) { _, change in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Badge(text: change.kind.label, tint: change.kind.tint)
                                .frame(width: 74, alignment: .leading)
                            Text(change.text)
                                .font(.caption)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if release.id != releases.last?.id { Divider() }
            }
        }
    }

    // MARK: Data

    private func newest(on platform: String) -> ClientSighting? {
        payload?.clients
            .filter { $0.platform == platform }
            .max { $0.version.compare($1.version, options: .numeric) == .orderedAscending }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            payload = try await MetaAPI.releases()
            olderAPI = nil
            error = nil
        } catch APIError.notFound {
            // Not an error so much as a deploy order: this API predates the
            // endpoint. Say which version it is instead of "no longer exists".
            payload = nil
            olderAPI = try? await MetaAPI.version()
            error = olderAPI == nil ? APIError.notFound.localizedDescription : nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
