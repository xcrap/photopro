import Foundation
import Observation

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

    private let storageKey = "photopro-settings"
    private let defaults: UserDefaults
    /// Written by the builds that always showed 24-hour times until the user chose otherwise.
    private static let earlierBuildKeys = ["photopro-location", "photopro-weather-cache-v2"]

    /// - Parameter locale: gives the time format of a new install (its 12- or 24-hour clock).
    init(defaults: UserDefaults = .standard, locale: Locale = .current) {
        self.defaults = defaults
        // Load from storage or use defaults. A missing or unreadable preference keeps its default.
        let state = defaults.data(forKey: storageKey).flatMap { try? JSONDecoder().decode(StoredState.self, from: $0) }
        // Earlier builds stored no settings until one changed. Their data without settings means an
        // update, which keeps the 24-hour clock it had; only a new install follows the locale.
        let isUpdate = state == nil && Self.earlierBuildKeys.contains { defaults.object(forKey: $0) != nil }
        self.timeFormat = state?.timeFormat ?? (isUpdate ? .twentyFourHour : Self.defaultTimeFormat(for: locale))
        self.eclipseYearsRange = Self.clampedYearsRange(state?.eclipseYearsRange ?? 2)
        // Store the choice now, so the next launch does not take this install for an earlier build.
        if state == nil { saveToStorage() }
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
    }

    private func saveToStorage() {
        let state = StoredState(timeFormat: timeFormat, eclipseYearsRange: eclipseYearsRange)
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
    }
}
