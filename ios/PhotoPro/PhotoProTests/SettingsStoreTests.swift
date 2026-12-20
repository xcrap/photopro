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
            #expect(SettingsStore(defaults: defaults, locale: Locale(identifier: "pt_PT")).timeFormat == .twentyFourHour)
            #expect(SettingsStore(defaults: defaults, locale: Locale(identifier: "en_US")).eclipseYearsRange == 2)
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
