import SwiftUI

nonisolated struct AdminCatalogModel: Codable, Hashable, Sendable {
    let make: DeviceMake
    let name: String
}

enum AdminCatalogAPI {
    static func list() async throws -> [AdminCatalogModel] {
        try await APIClient.shared.get("/v1/device-models")
    }

    static func add(make: DeviceMake, name: String) async throws -> AdminCatalogModel {
        try await APIClient.shared.post("/v1/device-models", json: [
            "make": make.rawValue,
            "name": name,
        ])
    }
}

struct DeviceModelsView: View {
    @State private var models: [AdminCatalogModel] = []
    @State private var make: DeviceMake = .apple
    @State private var name = ""
    @State private var isBusy = false
    @State private var error: String?

    var body: some View {
        Form {
            Section("Add Model") {
                Text("Add a model to the inventory picker on web and native. This does not create an inventory record.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Picker("Manufacturer", selection: $make) {
                    ForEach(DeviceMake.allCases, id: \.self) { item in
                        Text(item.displayName).tag(item)
                    }
                }
                TextField("Model name", text: $name, prompt: Text("iPhone 19"))
                Button("Add model") { Task { await add() } }
                    .disabled(isBusy || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || name.count > 80)
            }
            if let error {
                Section { Text(error).foregroundStyle(.red) }
            }
            Section("Shared Models") {
                if isBusy && models.isEmpty { ProgressView() }
                ForEach(models, id: \.self) { model in
                    LabeledContent(model.name, value: model.make.displayName)
                }
            }
        }
        .navigationTitle("Device Models")
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        error = nil
        do { models = try await AdminCatalogAPI.list() }
        catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }

    private func add() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        error = nil
        do {
            let model = try await AdminCatalogAPI.add(make: make, name: name)
            if !models.contains(model) { models.append(model) }
            name = ""
        } catch {
            self.error = error.localizedDescription
        }
    }
}
