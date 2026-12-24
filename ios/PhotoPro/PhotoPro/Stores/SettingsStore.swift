import Foundation
import Observation

/// Reads what the app has stored. iOS can start the app before the first unlock after a restart, when its
/// files are still locked. `UserDefaults` then reads as empty, without an error, and stays so until the app
/// starts again. Only the file behind it tells that from a new install.
enum StoredData {
    private static let ownFile = URL.libraryDirectory.appending(path: "Preferences/\(Bundle.main.bundleIdentifier ?? "").plist")

    /// - Parameter file: the file behind `defaults`, known for the app's own.
    /// - Throws: while the stored data is locked. Saving anything then would replace it.
    static func value(forKey key: String, in defaults: UserDefaults, file: URL? = nil) throws -> Any? {
        if let value = defaults.object(forKey: key) { return value }
        guard let file = file ?? (defaults === UserDefaults.standard ? ownFile : nil),
              FileManager.default.fileExists(atPath: file.path) else { return nil }
        let data = try Data(contentsOf: file)
        let stored = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        return stored?[key]
    }
}

@MainActor
@Observable
final class SettingsStore {
    static let eclipseYearsRangeBounds = 1...5

    var timeFormat: TimeFormat {
        didSet { saveToStorage() }
    }

    /// Always within 1–5. Clamped in `setEclipseYearsRange` — assigning a property from its own
    /// `didSet` under `@Observable` re-enters the observer forever (stack overflow).
    private(set) var eclipseYearsRange: Int

    /// The default keeps its identity. Only its rules can be customized.
    private(set) var defaultPreset = ScoringPreset.standard
    private(set) var scoringPresets: [ScoringPreset] = []
    private var selectedPresetID = ScoringPreset.standard.id

    var activePreset: ScoringPreset {
        scoringPresets.first { $0.id == selectedPresetID } ?? defaultPreset
    }

    func presetNameError(_ preset: ScoringPreset) -> String? {
        let name = preset.trimmedName
        if name.isEmpty { return "Enter a name." }
        if name.count > 40 { return "Use up to 40 characters." }
        if ([ScoringPreset.standard] + scoringPresets).contains(where: {
            $0.id != preset.id && $0.name.caseInsensitiveCompare(name) == .orderedSame
        }) { return "Choose a name that isn’t already in use." }
        return nil
    }

    @discardableResult
    func savePreset(_ preset: ScoringPreset, activate: Bool) -> Bool {
        guard isRead, preset.rules.isValid, presetNameError(preset) == nil else { return false }
        var copy = preset
        copy.name = preset.trimmedName
        if preset.isStandard {
            guard copy.name == ScoringPreset.standard.name else { return false }
            defaultPreset.rules = preset.rules
        } else if let index = scoringPresets.firstIndex(where: { $0.id == preset.id }) {
            scoringPresets[index] = copy
        } else {
            scoringPresets.append(copy)
        }
        if activate { selectedPresetID = copy.id }
        saveToStorage()
        return true
    }

    func resetDefaultPreset() {
        savePreset(.standard, activate: false)
    }

    func selectPreset(_ preset: ScoringPreset) {
        guard isRead, preset.isStandard || scoringPresets.contains(where: { $0.id == preset.id }) else { return }
        selectedPresetID = preset.id
        saveToStorage()
    }

    func deletePreset(_ preset: ScoringPreset) {
        guard isRead, !preset.isStandard else { return }
        scoringPresets.removeAll { $0.id == preset.id }
        if selectedPresetID == preset.id { selectedPresetID = ScoringPreset.standard.id }
        saveToStorage()
    }

    private let storageKey = "photopro-settings"
    private let defaults: UserDefaults
    private let file: URL?
    private let locale: Locale
    @ObservationIgnored private var isRead = false
    /// Written by the builds that always showed 24-hour times until the user chose otherwise.
    private static let earlierBuildKeys = ["photopro-location", "photopro-weather-cache-v2"]

    /// - Parameters:
    ///   - file: see `StoredData`.
    ///   - locale: gives the time format of a new install (its 12- or 24-hour clock).
    init(defaults: UserDefaults = .standard, storedIn file: URL? = nil, locale: Locale = .current) {
        self.defaults = defaults
        self.file = file
        self.locale = locale
        timeFormat = Self.defaultTimeFormat(for: locale)
        eclipseYearsRange = 2
        readStored()
    }

    /// Reads the stored preferences, unless that is done. Nothing is saved before it succeeds.
    /// - Returns: `false` while they are locked (see `StoredData`).
    @discardableResult
    func readStored() -> Bool {
        guard !isRead else { return true }
        let stored: Any?
        do { stored = try StoredData.value(forKey: storageKey, in: defaults, file: file) } catch { return false }
        // A missing or unreadable preference keeps its default.
        let state = (stored as? Data).flatMap { try? JSONDecoder().decode(StoredState.self, from: $0) }
        // Earlier builds stored no settings until one changed. Their data without settings means an
        // update, which keeps the 24-hour clock it had; only a new install follows the locale.
        let isUpdate = state == nil && Self.earlierBuildKeys.contains { defaults.object(forKey: $0) != nil }
        timeFormat = state?.timeFormat ?? (isUpdate ? .twentyFourHour : Self.defaultTimeFormat(for: locale))
        eclipseYearsRange = Self.clampedYearsRange(state?.eclipseYearsRange ?? 2)
        if let rules = state?.defaultRules, rules.isValid { defaultPreset.rules = rules }
        for var preset in state?.presets ?? [] where !preset.isStandard && preset.rules.isValid {
            preset.name = preset.trimmedName
            guard !scoringPresets.contains(where: { $0.id == preset.id }), presetNameError(preset) == nil else { continue }
            scoringPresets.append(preset)
        }
        if let id = state?.selectedPresetID, scoringPresets.contains(where: { $0.id == id }) {
            selectedPresetID = id
        }
        isRead = true
        // Store the choice now, so the next launch does not take this install for an earlier build.
        if state == nil { saveToStorage() }
        return true
    }

    func setEclipseYearsRange(_ value: Int) {
        let clamped = Self.clampedYearsRange(value)
        guard clamped != eclipseYearsRange else { return }
        eclipseYearsRange = clamped
        saveToStorage()
    }

    private static func clampedYearsRange(_ value: Int) -> Int {
        min(eclipseYearsRangeBounds.upperBound, max(eclipseYearsRangeBounds.lowerBound, value))
    }

    private static func defaultTimeFormat(for locale: Locale) -> TimeFormat {
        switch locale.hourCycle {
        case .zeroToEleven, .oneToTwelve: .twelveHour
        default: .twentyFourHour
        }
    }

    fileprivate struct StoredState: Codable {
        var timeFormat: TimeFormat?
        var eclipseYearsRange: Int?
        var defaultRules: ScoringRules?
        var presets: [ScoringPreset]?
        var selectedPresetID: String?
    }

    private func saveToStorage() {
        guard isRead else { return }
        let state = StoredState(timeFormat: timeFormat, eclipseYearsRange: eclipseYearsRange,
                                defaultRules: defaultPreset.rules == .standard ? nil : defaultPreset.rules,
                                presets: scoringPresets, selectedPresetID: selectedPresetID)
        if let data = try? JSONEncoder().encode(state) {
            defaults.set(data, forKey: storageKey)
        }
    }
}

/// Lenient: a missing or unreadable preference (an unknown time format from a newer build) is `nil`
/// and keeps its default, without losing the other one. Extra fields are ignored.
extension SettingsStore.StoredState {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        timeFormat = try? container.decodeIfPresent(TimeFormat.self, forKey: .timeFormat)
        eclipseYearsRange = try? container.decodeIfPresent(Int.self, forKey: .eclipseYearsRange)
        defaultRules = try? container.decodeIfPresent(ScoringRules.self, forKey: .defaultRules)
        selectedPresetID = try? container.decodeIfPresent(String.self, forKey: .selectedPresetID)
        // Skip a malformed preset without discarding the rest of the library.
        if var items = try? container.nestedUnkeyedContainer(forKey: .presets) {
            var valid: [ScoringPreset] = []
            while !items.isAtEnd {
                let item = try items.superDecoder()
                if let preset = try? ScoringPreset(from: item) { valid.append(preset) }
            }
            presets = valid
        }
    }
}
