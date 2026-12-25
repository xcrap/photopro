import SwiftUI

struct ScoringPresetsPage: View {
    @Environment(SettingsStore.self) private var settings
    @State private var optionsID: String?
    @State private var draft: ScoringPreset?
    @State private var deletion: ScoringPreset?
    @State private var resettingDefault = false

    var body: some View {
        Form {
            Section {
                presetRow(settings.defaultPreset)
                ForEach(settings.scoringPresets) { preset in
                    presetRow(preset)
                }
            } header: {
                Text("Choose a preset")
            } footer: {
                Text("Your choice updates forecasts, event scores, widgets and good light alerts for every location. Sun and Moon times stay the same.")
            }

            Section {
                Button {
                    draft = ScoringPreset(name: "", rules: settings.defaultPreset.rules)
                } label: {
                    Label("New Preset", systemImage: "plus")
                }
                .accessibilityIdentifier("newScoringPreset")
            } footer: {
                Text("New presets start with your current PhotoPro settings. Use the menu next to PhotoPro to edit or reset the default.")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Scoring Presets")
        .toolbarTitleDisplayMode(.inline)
        .sheet(item: $draft) { preset in
            ScoringEditor(preset: preset, settings: settings)
        }
        .alert("Reset PhotoPro to its original settings?", isPresented: $resettingDefault) {
            Button("Cancel", role: .cancel) {}
            Button("Reset PhotoPro", role: .destructive) { settings.resetDefaultPreset() }
        } message: {
            Text("This restores all four scoring profiles and unlinks sunset from sunrise. Your other presets stay the same.")
        }
        .alert("Delete \(deletion?.name ?? "preset")?", isPresented: Binding(
            get: { deletion != nil }, set: { if !$0 { deletion = nil } }
        ), presenting: deletion) { preset in
            Button("Cancel", role: .cancel) {}
            Button("Delete Preset", role: .destructive) { settings.deletePreset(preset) }
        } message: { preset in
            if settings.activePreset.id == preset.id { Text("PhotoPro will become active again.") }
        }
    }

    private func presetRow(_ preset: ScoringPreset) -> some View {
        let active = settings.activePreset.id == preset.id
        let defaultLabel = preset.rules == .standard ? "Default" : "Edited default"
        return HStack {
            Button {
                settings.selectPreset(preset)
            } label: {
                HStack(spacing: Theme.spacingMD) {
                    Image(systemName: active ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(active ? Theme.sunAccent : Theme.mutedForeground)
                        .font(.title3)
                    VStack(alignment: .leading, spacing: Theme.spacingXS) {
                        Text(preset.name).foregroundStyle(Theme.foreground)
                        if preset.isStandard {
                            Text(defaultLabel).font(.caption).foregroundStyle(Theme.mutedForeground)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(preset.name)
            .accessibilityValue(preset.isStandard ? defaultLabel : "")
            .accessibilityAddTraits(active ? .isSelected : [])
            .accessibilityIdentifier("selectPreset.\(preset.name)")

            Button {
                optionsID = preset.id
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Options for \(preset.name)")
            .accessibilityIdentifier("presetMenu.\(preset.name)")
            .confirmationDialog(preset.name, isPresented: Binding(
                get: { optionsID == preset.id }, set: { if !$0 { optionsID = nil } }
            ), titleVisibility: .visible) {
                Button("Edit") { draft = preset }
                Button("Duplicate") { draft = duplicate(preset) }
                if preset.isStandard {
                    Button("Reset to Original", role: .destructive) { resettingDefault = true }
                        .disabled(preset.rules == .standard)
                } else {
                    Button("Delete", role: .destructive) { deletion = preset }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    private func duplicate(_ preset: ScoringPreset) -> ScoringPreset {
        var index = 1
        var copy = ScoringPreset(name: "", rules: preset.rules)
        repeat {
            let suffix = index == 1 ? " Copy" : " Copy \(index)"
            copy.name = String(preset.name.prefix(40 - suffix.count)) + suffix
            index += 1
        } while settings.presetNameError(copy) != nil
        return copy
    }
}

private struct ScoringEditor: View {
    let settings: SettingsStore
    let isNew: Bool
    @State private var draft: ScoringPreset
    @State private var activate: Bool
    @State private var profile = WeatherProfile.sunset
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var naming: Bool

    init(preset: ScoringPreset, settings: SettingsStore) {
        self.settings = settings
        let isNew = !preset.isStandard && !settings.scoringPresets.contains { $0.id == preset.id }
        self.isNew = isNew
        _draft = State(initialValue: preset)
        _activate = State(initialValue: isNew)
    }

    var body: some View {
        NavigationStack {
            Form {
                if !draft.isStandard || settings.activePreset.id != draft.id {
                    Section {
                        if !draft.isStandard {
                            TextField("Preset name", text: $draft.name)
                                .accessibilityIdentifier("presetName")
                                .focused($naming)
                                .submitLabel(.done)
                                .onSubmit { naming = false }
                        }
                        if settings.activePreset.id != draft.id {
                            Toggle("Use after saving", isOn: $activate)
                        }
                    } footer: {
                        if !draft.name.isEmpty, let error = settings.presetNameError(draft) {
                            Text(error).foregroundStyle(Theme.destructive)
                        }
                    }
                }
                Section {
                    if typeSize >= .xxLarge {
                        profilePicker.pickerStyle(.menu)
                            .accessibilityIdentifier("scoringProfile")
                    } else {
                        profilePicker.pickerStyle(.segmented)
                    }
                    if profile == .sunset {
                        Toggle("Use sunrise settings", isOn: $draft.rules.sunsetUsesSunrise)
                            .accessibilityIdentifier("sunsetUsesSunrise")
                    }
                    ScorePreview(profile: profile, rules: draft.rules)
                } header: {
                    Text("Shooting conditions")
                } footer: {
                    if profile == .clearSky { Text("Use these settings for eclipses, full moons and Moon alignments.") }
                }
                if profile == .sunset && draft.rules.sunsetUsesSunrise {
                    Section {
                        Button("Edit sunrise settings") { profile = .sunrise }
                    } footer: {
                        Text("Sunset follows changes to sunrise. Turn off Use sunrise settings to restore your separate sunset settings.")
                    }
                } else {
                    RuleEditor(profile: profile, rule: $draft.rules[profile], nightHours: $draft.rules.nightHours)
                        .id(profile)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle(draft.isStandard ? "Edit PhotoPro" : isNew ? "New Preset" : "Edit Preset")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if settings.savePreset(draft, activate: activate) { dismiss() }
                    }
                    .disabled(settings.presetNameError(draft) != nil || !draft.rules.isValid)
                    .accessibilityIdentifier("saveScoringPreset")
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var profilePicker: some View {
        Picker("Shoot", selection: $profile) {
            ForEach(WeatherProfile.allCases, id: \.self) { option in
                Text(option == .clearSky ? "Events" : option.label).tag(option)
            }
        }
    }
}

/// A fixed example makes edits comparable even offline or outside a forecast window.
private struct ScorePreview: View {
    let profile: WeatherProfile
    let rules: ScoringRules
    @State private var showDetails = false

    var body: some View {
        let sun = profile.isSunEvent
        let weather = HourlyWeather(
            time: .distantPast, windSpeed: sun ? 20 : 10, cloudCover: sun ? 40 : 20,
            cloudCoverLow: 10, cloudCoverMid: 0, cloudCoverHigh: sun ? 40 : 15, humidity: 75, precipitation: 0.2
        )
        let score = WeatherScoring.scoreWeatherConditions(profile: profile, weather: weather, moonlight: 25, rules: rules).score
        let original = WeatherScoring.scoreWeatherConditions(profile: profile, weather: weather, moonlight: 25).score
        return HStack(spacing: Theme.spacingMD) {
            ScoreRing(score: score, size: 48)
            VStack(alignment: .leading, spacing: Theme.spacingXS) {
                Text("Example hour").font(.subheadline.weight(.semibold))
                Text("Original PhotoPro \(original)/100")
                    .font(.caption).foregroundStyle(Theme.mutedForeground)
            }
            Spacer(minLength: 0)
            Button {
                showDetails = true
            } label: {
                Image(systemName: "info.circle").frame(width: 44, height: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Example conditions")
            .popover(isPresented: $showDetails) {
                VStack(alignment: .leading, spacing: Theme.spacingSM) {
                    Text("Example conditions").font(.headline)
                    Text(sun ? "10% low cloud and 40% high cloud" : "20% total cloud, up to 15% in any layer")
                    Text("Wind \(Int(weather.windSpeed)) km/h")
                    if !sun { Text("75% humidity") }
                    Text("0.2 mm of rain")
                    if profile == .night { Text("25% effective moonlight") }
                    Text("This example stays the same as you edit. Your forecast uses the weather at your location.")
                        .font(.caption)
                        .foregroundStyle(Theme.mutedForeground)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.subheadline)
                .padding(Theme.spacingLG)
                .frame(idealWidth: 280, maxWidth: 320)
                .presentationCompactAdaptation(.popover)
            }
        }
        .accessibilityIdentifier("scorePreview")
    }
}

private struct RuleEditor: View {
    let profile: WeatherProfile
    @Binding var rule: ScoreRule
    @Binding var nightHours: Int
    @State private var resetting = false

    var body: some View {
        Section {
            ForEach(rule.factors, id: \.self) { factor in
                WeightSlider(factor: factor, rule: $rule)
                    .tint(Theme.accent(for: profile))
            }
        } header: {
            Text("\(profile.label) weights")
        } footer: {
            Text("Moving one slider adjusts the others to keep the total at 100%.")
        }

        if profile.isSunEvent {
            Section("Color") {
                VStack(alignment: .leading) {
                    LabeledContent("Ideal high cloud", value: "\(rule.idealHighCloud)%")
                    Slider(value: Binding(get: { Double(rule.idealHighCloud) }, set: { rule.idealHighCloud = Int($0) }),
                           in: 0...100, step: 1) { Text("Ideal high cloud") }
                        .tint(Theme.sunAccent)
                        .accessibilityValue("\(rule.idealHighCloud) percent")
                        .accessibilityIdentifier("idealHighCloud")
                }
            }
        }
        Section {
            Stepper("Full points up to \(rule.idealWind) km/h", value: $rule.idealWind, in: 0...(rule.maxWind - 1))
            Stepper("Zero points at \(rule.maxWind) km/h", value: $rule.maxWind, in: (rule.idealWind + 1)...100)
        } header: {
            Text("Wind")
        } footer: {
            Text("Wind points decrease between these speeds. Strong gusts count too.")
        }

        Section {
            Stepper("Rain penalty \(rule.rainPenalty)% per mm", value: $rule.rainPenalty, in: 0...40)
            if !profile.isSunEvent { Toggle("Limit score for clouds", isOn: $rule.limitClouds) }
            if profile == .night { Toggle("Limit score for moonlight", isOn: $rule.limitMoon) }
        } header: {
            Text("Score limits")
        } footer: {
            Text("Rain reduces the total for up to 2.5 mm per hour. Set the penalty to zero to ignore it.")
            if !profile.isSunEvent {
                Text("A limit still applies at zero weight. Turn it off to ignore that factor completely.")
            }
        }

        if profile == .night {
            Section {
                Stepper(nightHours == 1 ? "1 hour" : "\(nightHours) hours", value: $nightHours, in: 1...6)
            } header: {
                Text("Night window")
            } footer: {
                Text("Look for up to this many hours in a row, favoring the darkest hours first.")
            }
        }
        Section {
            Button("Reset \(profile.label.lowercased()) to original settings") { resetting = true }
                .confirmationDialog("Reset these settings?", isPresented: $resetting) {
                    Button("Reset \(profile.label)", role: .destructive) {
                        rule = ScoringRules.standard[profile]
                        if profile == .night { nightHours = ScoringRules.standard.nightHours }
                    }
                }
        }
    }
}

private struct WeightSlider: View {
    let factor: ScoreFactor
    @Binding var rule: ScoreRule
    @State private var start: ScoreRule?

    var body: some View {
        let weight = rule.weights[factor, default: 0]
        VStack(alignment: .leading) {
            LabeledContent(factor.label, value: "\(weight)%").monospacedDigit()
            Slider(value: Binding(
                get: { Double(rule.weights[factor, default: 0]) },
                set: { rule = (start ?? rule).setting(factor, to: Int($0.rounded())) }
            ), in: 0...100, step: 1) {
                Text(factor.label)
            } onEditingChanged: { editing in
                start = editing ? rule : nil
            }
            .accessibilityValue("\(weight) percent")
            .accessibilityIdentifier("presetWeight.\(factor.rawValue)")
        }
    }
}
