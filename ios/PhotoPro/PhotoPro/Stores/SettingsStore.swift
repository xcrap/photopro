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
    }

    private func saveToStorage() {
        guard isRead else { return }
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
