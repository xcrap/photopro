import Foundation
import Testing
@testable import PhotoPro

@MainActor
struct SettingsStoreTests {
    private let storageKey = "photopro-settings"

    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let suite = "SettingsStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(defaults)
    }

    @Test func newInstallFollowsTheLocaleClock() throws {
        try withDefaults { defaults in
            #expect(SettingsStore(defaults: defaults, locale: Locale(identifier: "en_US")).timeFormat == .twelveHour)
            // The choice is stored at once, so it survives the app's own data and a change of locale.
            defaults.set(Data("{}".utf8), forKey: "photopro-location")
            let second = SettingsStore(defaults: defaults, locale: Locale(identifier: "pt_PT"))
            #expect(second.timeFormat == .twelveHour)
            #expect(second.eclipseYearsRange == 2)
        }
        try withDefaults { defaults in
            #expect(SettingsStore(defaults: defaults, locale: Locale(identifier: "pt_PT")).timeFormat == .twentyFourHour)
        }
    }

    @Test func anUpdateFromABuildWithoutStoredSettingsKeepsThe24HourClock() throws {
        for key in ["photopro-location", "photopro-weather-cache-v2"] {
            try withDefaults { defaults in
                defaults.set(Data("{}".utf8), forKey: key)
                #expect(SettingsStore(defaults: defaults, locale: Locale(identifier: "en_US")).timeFormat == .twentyFourHour)
                // And it stays so once the app has stored its settings.
                #expect(SettingsStore(defaults: defaults, locale: Locale(identifier: "en_US")).timeFormat == .twentyFourHour)
            }
        }
    }

    @Test func savedPreferenceIsLeftAlone() throws {
        try withDefaults { defaults in
            defaults.set(Data(#"{"timeFormat":"24h","eclipseYearsRange":4}"#.utf8), forKey: storageKey)
            let settings = SettingsStore(defaults: defaults, locale: Locale(identifier: "en_US"))
            #expect(settings.timeFormat == .twentyFourHour)
            #expect(settings.eclipseYearsRange == 4)

            settings.timeFormat = .twelveHour
            #expect(SettingsStore(defaults: defaults, locale: Locale(identifier: "pt_PT")).timeFormat == .twelveHour)
        }
    }

    @Test func unreadablePreferenceKeepsTheOther() throws {
        try withDefaults { defaults in
            defaults.set(Data(#"{"timeFormat":"36h","eclipseYearsRange":4,"theme":"dark"}"#.utf8), forKey: storageKey)
            let settings = SettingsStore(defaults: defaults, locale: Locale(identifier: "pt_PT"))
            #expect(settings.timeFormat == .twentyFourHour)
            #expect(settings.eclipseYearsRange == 4)
        }
    }
}
