//
//  DeviceFormView.swift
//  myDeviceRecords
//

import SwiftUI

struct DeviceFormView: View {
    enum Mode {
        case create
        case edit(Device)

        var isEditing: Bool { if case .edit = self { true } else { false } }
        var title: String { isEditing ? "Edit Unit" : "New Unit" }
    }

    @Environment(InventoryStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    /// Sentinel for the "Other…" row in the country and carrier pickers. Not a
    /// storable value — picking it clears the field and reveals a text input,
    /// so a record can never end up with the literal string on the wire.
    private static let otherChoice = "__other__"

    let mode: Mode
    @State private var draft: Device
    @State private var catalog: [AdminCatalogModel] = []
    @State private var catalogUnavailable = false
    @FocusState private var imeiFocused: Bool

    /// Which picker row is showing. Held apart from the draft so clearing the
    /// free-text field doesn't snap the picker back to the first option mid-edit.
    @State private var countryChoice: String
    @State private var carrierChoice: String

    /// The field the camera is currently filling, if any.
    @State private var scanning: ScanField?

    @State private var byodCarrier: Carrier?

    init(mode: Mode) {
        self.mode = mode
        let device: Device = switch mode {
        case .create: .blank()
        case .edit(let existing): existing
        }
        _draft = State(initialValue: device)

        // A record already holding a value outside the offered list opens on
        // "Other" with that value intact.
        _countryChoice = State(
            initialValue: Catalog.isListedCountry(device.country)
                ? device.country.trimmed
                : Self.otherChoice
        )
        let carrier = device.carrier.trimmed
        _carrierChoice = State(
            initialValue: carrier.isEmpty || Catalog.isListedCarrier(carrier)
                ? carrier
                : Self.otherChoice
        )
    }

    private var validity: IMEIValidity { IMEI.validate(draft.imei) }

    /// A duplicate is only a problem if it collides with a *different* record.
    private var isDuplicate: Bool {
        store.devices.contains { $0.imei == draft.imei && $0.id != draft.id }
    }

    private var hasCarrier: Bool {
        !Catalog.requiresCarrier(draft.make) || !draft.carrier.trimmed.isEmpty
    }

    private var canSave: Bool { validity.isValid && hasCarrier }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    livePreview
                    imeiCard
                    hardwareCard
                    statusCard
                    lineCard
                    rewardCard
                    logisticsCard
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .ambientBackground()
            .navigationTitle(mode.title)
            .inlineNavigationTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
            }
            .sensoryFeedback(.success, trigger: canSave) { _, new in new }
            .sheet(item: $scanning) { field in
                ScannerSheet(field: field) { value in apply(value, to: field) }
                    .macSheetFrame(minWidth: 560, minHeight: 520)
            }
            .sheet(item: $byodCarrier) { carrier in
                // Applies to the draft only — nothing reaches the server until
                // this form is saved.
                BYODCheckSheet(device: draft, carrier: carrier) { updated in
                    var merged = updated
                    // The sheet works from a snapshot taken when it opened, so
                    // the id and anything typed since must survive its return.
                    merged.id = draft.id
                    draft = merged
                }
                .macSheetFrame(minWidth: 620, minHeight: 720)
            }
        }
    }

    /// Writes a scanned value into the field it was scanned for. The value
    /// arrives already normalized and shape-checked, so there is nothing left
    /// to validate here.
    private func apply(_ value: String, to field: ScanField) {
        switch field {
        case .imei: draft.imei = value
        case .imei2: draft.imei2 = value
        case .iccid: draft.iccid = value
        }
    }

    /// The camera button that sits beside a scannable field.
    private func scanButton(_ field: ScanField) -> some View {
        Button {
            scanning = field
        } label: {
            Image(systemName: "barcode.viewfinder")
                .font(.title3)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.accent)
        .help(field.title)
        .accessibilityLabel(field.title)
    }

    // MARK: - Live preview

    private var livePreview: some View {
        HStack(spacing: 14) {
            DeviceGlyph(device: draft, size: 62)
            VStack(alignment: .leading, spacing: 5) {
                Text(draft.modelDisplayName)
                    .font(.headline)
                Text(draft.imei.isEmpty ? "IMEI pending" : draft.formattedIMEI)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                HStack(spacing: 5) {
                    Badge(text: draft.storage.displayName, tint: .indigo)
                    Badge(
                        text: draft.status.shortName,
                        symbol: draft.status.symbol,
                        tint: draft.status.tint,
                        filled: true
                    )
                }
            }
            Spacer(minLength: 0)
        }
        .animation(.snappy(duration: 0.25), value: draft)
        .cardSurface(padding: 16)
    }

    // MARK: - IMEI

    private var imeiCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "IMEI", subtitle: "15 digits, Luhn-checked live", symbol: "number")

            HStack(spacing: 12) {
                TextField("000000000000000", text: $draft.imei)
                    .numericKeyboard()
                    .font(.system(.title3, design: .monospaced))
                    .focused($imeiFocused)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(.background.tertiary, in: .rect(cornerRadius: 14, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(validationColor.opacity(0.7), lineWidth: 1.5)
                    }
                    .onChange(of: draft.imei) { _, newValue in
                        // Keep the field numeric and bounded without fighting the keyboard.
                        let digits = String(newValue.filter(\.isNumber).prefix(15))
                        if digits != newValue { draft.imei = digits }
                    }

                scanButton(.imei)
            }

            HStack(spacing: 8) {
                ForEach(0..<15, id: \.self) { index in
                    Capsule()
                        .fill(index < draft.imei.count ? validationColor : Color.primary.opacity(0.12))
                        .frame(height: 4)
                }
            }
            .animation(.snappy(duration: 0.25), value: draft.imei.count)

            Label(
                isDuplicate && validity.isValid ? "Already in inventory — this will be a duplicate" : validity.message,
                systemImage: statusSymbol
            )
            .font(.caption.weight(.medium))
            .foregroundStyle(isDuplicate && validity.isValid ? .orange : validationColor)
            .contentTransition(.opacity)

            // Offered the moment the IMEI checks out, because this is when the
            // answer is worth most: what T-Mobile reports fills in the make,
            // model and capacity below rather than them being typed, and a
            // blocked IMEI is better known now than after the unit is filed.
            if validity.isValid {
                Divider()

                Text("Carrier check")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    ForEach(Carrier.allCases) { carrier in
                        Button {
                            byodCarrier = carrier
                        } label: {
                            HStack(spacing: 4) {
                                if draft.check(from: carrier) != nil {
                                    Image(systemName: "checkmark.seal.fill")
                                        .font(.caption2)
                                        .foregroundStyle(.green)
                                }
                                Text(carrier.shortName)
                            }
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(Color.secondary.opacity(0.15), in: .capsule)
                        }
                        .buttonStyle(.plain)
                    }
                }

                ForEach(draft.checkedCarriers) { carrier in
                    if let record = draft.check(from: carrier), let at = record.checkedAt {
                        Text("\(carrier.displayName): \(record.verdict.isEmpty ? "Checked" : record.verdict) · \(at.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .cardSurface(padding: 18)
    }

    private var validationColor: Color {
        switch validity {
        case .valid: isDuplicate ? .orange : .green
        case .empty: .secondary
        default: .red
        }
    }

    private var statusSymbol: String {
        switch validity {
        case .valid: isDuplicate ? "exclamationmark.triangle.fill" : "checkmark.seal.fill"
        case .empty: "number.circle"
        default: "xmark.seal.fill"
        }
    }

    // MARK: - Hardware

    /// Models for one make, plus the catalogue-wide `other` — and the record's
    /// current model, so opening an odd record never silently changes it.
    private func modelChoices(for make: DeviceMake) -> [DeviceModel] {
        var models = DeviceModel.allCases.filter { $0.make == make && $0 != .other }
        if draft.model != .other, !models.contains(draft.model), draft.model.make == make {
            models.append(draft.model)
        }
        return models + [.other]
    }

    private var customModelNames: [String] {
        var names = catalog.filter { $0.make == draft.make }.map(\.name)
        if let current = draft.catalogModel, !names.contains(current) { names.append(current) }
        return names
    }

    private var modelSelection: Binding<String> {
        Binding {
            draft.catalogModel.map { "catalog:" + $0 } ?? draft.model.rawValue
        } set: { value in
            if value.hasPrefix("catalog:") {
                draft.model = .other
                draft.catalogModel = String(value.dropFirst("catalog:".count))
            } else if let model = DeviceModel(rawValue: value) {
                draft.catalogModel = nil
                draft.model = model
            }
        }
    }

    /// The model's capacities plus "unknown", and the current value if it is
    /// off-catalogue — so an old record keeps what it says.
    private var storageChoices: [StorageTier] {
        var tiers = draft.model.storageTiers + [.unknown]
        if !tiers.contains(draft.storage) { tiers.append(draft.storage) }
        return tiers
    }

    private var finishChoices: [DeviceColor] {
        var finishes = draft.model.finishes
        if draft.color != .unknown, !finishes.contains(draft.color) { finishes.append(draft.color) }
        return finishes
    }

    private var hardwareCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Hardware", symbol: "cpu.fill")

            Picker("Manufacturer", selection: $draft.make) {
                ForEach(DeviceMake.allCases, id: \.self) { make in
                    Text(make.displayName).tag(make)
                }
            }
            .onChange(of: draft.make) { _, newMake in
                draft.catalogModel = nil
                // Keep the pair coherent: switching manufacturer drops a model
                // that belongs to the old one rather than leaving an iPhone
                // labelled Samsung. Same rule as the web form.
                if draft.model != .other, draft.model.make != newMake {
                    draft.model = modelChoices(for: newMake).first ?? .other
                }
                draft.color = draft.model.fitting(draft.color)
            }

            // Narrowed to the chosen make, so the picker isn't a scroll past
            // every model of every manufacturer.
            Picker("Model", selection: modelSelection) {
                ForEach(modelChoices(for: draft.make), id: \.self) { model in
                    Text(model.displayName).tag(model.rawValue)
                }
                ForEach(customModelNames, id: \.self) { name in
                    Text(name).tag("catalog:" + name)
                }
            }
            .task {
                do { catalog = try await AdminCatalogAPI.list() }
                catch { if !Task.isCancelled { catalogUnavailable = true } }
            }
            .onChange(of: draft.model) { _, newModel in
                // Follow the model's manufacturer unless the user has already
                // said otherwise — picking "Galaxy S25" and being left on
                // Apple is a silent mis-file waiting to happen. `other` is
                // excluded because it belongs to every maker.
                if newModel != .other { draft.make = newModel.make }
                // Finish and capacity follow the model: an 18 Pro has no
                // Cosmic Orange and no 128 GB, so a carried-over value would
                // be a guess.
                if draft.catalogModel == nil {
                    draft.color = newModel.fitting(draft.color)
                    draft.storage = newModel.fitting(draft.storage)
                }
            }

            if catalogUnavailable {
                Text("Shared device models are unavailable.").font(.caption).foregroundStyle(.secondary)
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Capacity").font(.subheadline).foregroundStyle(.secondary)
                Picker("Capacity", selection: $draft.storage) {
                    ForEach(storageChoices, id: \.self) { tier in
                        Text(tier.displayName).tag(tier)
                    }
                }
                .pickerStyle(.segmented)
            }

            // Finishes are offered where the model has a known palette (Apple,
            // and the current Samsung lines). Elsewhere a picker would invite a
            // guess, and a guessed finish counts as a real one.
            if draft.make.isApple || draft.model.recordsFinish || draft.catalogModel != nil {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Finish").font(.subheadline).foregroundStyle(.secondary)
                    HStack(spacing: 14) {
                        ForEach(finishChoices, id: \.self) { color in
                            Button {
                                withAnimation(.snappy) { draft.color = color }
                            } label: {
                                Circle()
                                    .fill(Theme.gradient(color.tint))
                                    .frame(width: 38, height: 38)
                                    .overlay {
                                        // Space Black needs a stronger edge to stay
                                        // visible against a dark card.
                                        Circle().strokeBorder(.primary.opacity(0.3), lineWidth: 1)
                                    }
                                    .overlay {
                                        if draft.color == color {
                                            Circle()
                                                .strokeBorder(Theme.accent, lineWidth: 2.5)
                                                .padding(-4)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer(minLength: 0)
                    }
                    Text(draft.color.displayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Toggle(isOn: $draft.isUsed) {
                Label("Previously used", systemImage: "arrow.triangle.2.circlepath")
                    .font(.subheadline)
            }
            .tint(Theme.accent)
        }
        .cardSurface(padding: 18)
    }

    // MARK: - Status

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Status", symbol: "flag.fill")

            FlowLayout(spacing: 8) {
                ForEach(DeviceStatus.allCases, id: \.self) { status in
                    FilterChip(
                        label: status.shortName,
                        symbol: status.symbol,
                        tint: status.tint,
                        isOn: draft.status == status
                    ) {
                        withAnimation(.snappy) { draft.status = status }
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("Activation").font(.subheadline).foregroundStyle(.secondary)
                Picker("Activation", selection: $draft.activation) {
                    ForEach(Activation.allCases, id: \.self) { state in
                        Text(state.displayName).tag(state)
                    }
                }
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Blacklist").font(.subheadline).foregroundStyle(.secondary)
                Picker("Blacklist", selection: $draft.blacklist) {
                    ForEach(BlacklistState.allCases, id: \.self) { state in
                        Text(state.displayName).tag(state)
                    }
                }
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("SIM Lock").font(.subheadline).foregroundStyle(.secondary)
                Picker("SIM Lock", selection: $draft.lock) {
                    ForEach(LockState.allCases, id: \.self) { state in
                        Text(state.displayName).tag(state)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
        .cardSurface(padding: 18)
    }

    // MARK: - Line assignment

    /// Who is carrying the unit and on which number. Blank throughout the
    /// Apple sheet, so nothing here is required.
    private var lineCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(
                title: "Line",
                subtitle: "Optional — non-Apple stock only",
                symbol: "phone.fill"
            )

            LabeledContent("Phone Number") {
                TextField("214-656-0281", text: $draft.phoneNumber)
                    .multilineTextAlignment(.trailing)
                    .phoneKeyboard()
                    .onChange(of: draft.phoneNumber) { _, newValue in
                        // Stored as bare digits so two records holding the same
                        // line compare equal however either was typed.
                        let digits = Phone.normalize(newValue)
                        if digits != newValue { draft.phoneNumber = digits }
                    }
            }

            if draft.hasLine {
                Text(draft.formattedPhoneNumber)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }

            Divider()

            LabeledContent("ICCID") {
                HStack(spacing: 10) {
                    TextField("SIM serial", text: $draft.iccid)
                        .multilineTextAlignment(.trailing)
                        .numericKeyboard()
                        .onChange(of: draft.iccid) { _, newValue in
                            let digits = Phone.normalizeICCID(newValue)
                            if digits != newValue { draft.iccid = digits }
                        }
                    scanButton(.iccid)
                }
            }

            if draft.status.isInService, draft.hasLine, !draft.hasSIM {
                Label(
                    "In service on a line with no SIM recorded — it can't be reconciled against a bill.",
                    systemImage: DeviceIssue.missingSIM.symbol
                )
                .font(.caption)
                .foregroundStyle(.orange)
            }

            Divider()

            LabeledContent("Assigned To") {
                TextField("Holder", text: $draft.assignedTo)
                    .multilineTextAlignment(.trailing)
            }

            Toggle(isOn: $draft.isPrimary) {
                Label("Primary line", systemImage: "star.fill")
                    .font(.subheadline)
            }
            .tint(Theme.accent)

            Divider()

            LabeledContent("Second IMEI") {
                HStack(spacing: 10) {
                    TextField("Dual-SIM only", text: $draft.imei2)
                        .multilineTextAlignment(.trailing)
                        .numericKeyboard()
                        .font(.system(.body, design: .monospaced))
                        .onChange(of: draft.imei2) { _, newValue in
                            let digits = String(newValue.filter(\.isNumber).prefix(15))
                            if digits != newValue { draft.imei2 = digits }
                        }
                    scanButton(.imei2)
                }
            }

            LabeledContent("Serial Number") {
                TextField("Optional", text: $draft.serialNumber)
                    .multilineTextAlignment(.trailing)
                    .uppercaseInput()
            }
        }
        .cardSurface(padding: 18)
    }

    // MARK: - Reward

    private var rewardCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(
                title: "Reward",
                subtitle: "\(claimGroupSize) units make one claim",
                symbol: "gift.fill"
            )

            // Editing one unit's reward state here is deliberately allowed but
            // secondary: a real claim moves four units at once, which is the
            // Claims screen's job. This exists for correcting a single record.
            FlowLayout(spacing: 8) {
                ForEach(RewardState.allCases, id: \.self) { state in
                    FilterChip(
                        label: state.displayName,
                        symbol: state.symbol,
                        tint: state.tint,
                        isOn: draft.rewardState == state
                    ) {
                        withAnimation(.snappy) {
                            draft.rewardState = state
                            if state == .free {
                                // A unit that is free but still carries someone's
                                // name would keep showing up in their claim group.
                                draft.claimedBy = ""
                                draft.claimReference = ""
                                draft.claimedAt = nil
                            } else if state == .claimed, draft.claimedAt == nil {
                                draft.claimedAt = Date()
                            }
                        }
                    }
                }
            }

            if draft.rewardState != .free {
                Divider()

                LabeledContent("Claimed By") {
                    TextField("Holder", text: $draft.claimedBy)
                        .multilineTextAlignment(.trailing)
                }

                LabeledContent("Reference") {
                    TextField("Claim reference", text: $draft.claimReference)
                        .multilineTextAlignment(.trailing)
                }
            }

            Divider()

            Toggle(isOn: $draft.isNonUS) {
                Label("Not a US-market unit", systemImage: "globe.badge.chevron.backward")
                    .font(.subheadline)
            }
            .tint(.blue)

            // Ineligibility wins over reward state, so say so plainly rather
            // than letting the chips above imply the unit is still in play.
            if draft.availability.isIneligible {
                Label(draft.availability.detail, systemImage: draft.availability.symbol)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(draft.availability.tint)
            }
        }
        .cardSurface(padding: 18)
    }

    // MARK: - Logistics

    private var logisticsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Logistics", symbol: "shippingbox.fill")

            // A list with an escape hatch rather than free text: three origins
            // cover almost the whole fleet, and "USA" typed as "US" or "usa"
            // splits one country across three rows of every country count.
            Picker("Country", selection: $countryChoice) {
                ForEach(Catalog.countries, id: \.self) { country in
                    Text(country).tag(country)
                }
                Text("Other…").tag(Self.otherChoice)
            }
            .onChange(of: countryChoice) { _, choice in
                // Cleared rather than carried into the free field — an "Other"
                // still reading USA is the mistake this invites.
                draft.country = choice == Self.otherChoice ? "" : choice
            }

            if countryChoice == Self.otherChoice {
                LabeledContent("Country") {
                    TextField("Country of origin", text: $draft.country)
                        .multilineTextAlignment(.trailing)
                        .uppercaseInput()
                }
            }

            Divider()

            // Samsung stock is bought carrier-by-carrier and the carrier is
            // what decides whether a unit can be activated, so there it is a
            // required choice from a fixed list. The rest of the fleet records
            // it loosely, and a list would only invite a wrong guess.
            if Catalog.requiresCarrier(draft.make) {
                Picker("Carrier", selection: $carrierChoice) {
                    Text("Select…").tag("")
                    ForEach(Catalog.carriers, id: \.self) { carrier in
                        Text(carrier).tag(carrier)
                    }
                    Text("Other…").tag(Self.otherChoice)
                }
                .onChange(of: carrierChoice) { _, choice in
                    draft.carrier = choice == Self.otherChoice ? "" : choice
                }

                if carrierChoice == Self.otherChoice {
                    LabeledContent("Carrier") {
                        TextField("Carrier", text: $draft.carrier)
                            .multilineTextAlignment(.trailing)
                    }
                }

                if !hasCarrier {
                    Label("Required on a Samsung unit.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.orange)
                }
            } else {
                LabeledContent("Carrier") {
                    TextField("Optional", text: $draft.carrier)
                        .multilineTextAlignment(.trailing)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Notes").font(.subheadline).foregroundStyle(.secondary)
                TextField("Anything worth flagging", text: $draft.remark, axis: .vertical)
                    .lineLimit(2...5)
                    .padding(10)
                    .background(.background.tertiary, in: .rect(cornerRadius: 12, style: .continuous))
            }
        }
        .cardSurface(padding: 18)
    }

    // MARK: - Save

    private func save() {
        // Dismiss immediately; the store applies the change optimistically and
        // rolls back with a banner if the server rejects it.
        let payload = draft
        let editing = mode.isEditing
        dismiss()
        Task {
            if editing {
                await store.update(payload)
            } else {
                await store.add(payload)
            }
        }
    }
}

#Preview {
    DeviceFormView(mode: .create)
        .environment(InventoryStore.preview())
}
