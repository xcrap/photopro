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

    // MARK: - Location form

    @Test func theLocationFormSavesToThePlaceItWasOpenedFor() throws {
        try withDefaults { defaults in
            let store = LocationStore(defaults: defaults, usesGPS: false, reverseGeocode: { _, _ in nil })
            let count = store.savedLocations.count
            store.addSavedLocation(name: "Lighthouse", latitude: 38.78, longitude: -9.5)
            let lighthouse = try #require(store.savedLocations.last)

            let edit = LocationForm.edit(lighthouse)
            #expect(edit.location == lighthouse)
            edit.save(name: "Old lighthouse", latitude: 38.781, longitude: -9.499, to: store)
            #expect(store.savedLocations.count == count + 1)
            #expect(store.savedLocations.last?.id == lighthouse.id)
            #expect(store.savedLocations.last?.name == "Old lighthouse")

            #expect(LocationForm.add.location == nil)
            LocationForm.add.save(name: "New beach", latitude: 38.7, longitude: -9.4, to: store)
            #expect(store.savedLocations.suffix(2).map(\.name) == ["Old lighthouse", "New beach"])
        }
    }
}
