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

    // MARK: - Locked data

    /// iOS can start the app before the first unlock after a restart. `UserDefaults` then stays empty until
    /// the app starts again, although its file is there.
    @Test func lockedDataIsNotReplacedAndIsReadOnceTheAppOpens() throws {
        let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).plist")
        defer { try? FileManager.default.removeItem(at: file) }
        try PropertyListSerialization.data(fromPropertyList: [
            storageKey: Data(#"{"timeFormat":"24h","eclipseYearsRange":4}"#.utf8),
            "photopro-location": Data("""
                {"latitude":37.741,"longitude":-25.6756,"name":"Ponta Delgada","gpsEnabled":true,"isGpsLocation":true,
                 "savedLocations":[{"id":"A","name":"Sete Cidades","latitude":37.86,"longitude":-25.79}],
                 "timeZoneIdentifier":"Atlantic/Azores","timeZoneSource":"coordinates"}
                """.utf8)
        ], format: .binary, options: 0).write(to: file)
        func setLocked(_ locked: Bool) throws {
            try FileManager.default.setAttributes([.posixPermissions: locked ? 0 : 0o600], ofItemAtPath: file.path)
        }
        try setLocked(true)
        try withDefaults { defaults in
            let settings = SettingsStore(defaults: defaults, storedIn: file, locale: Locale(identifier: "en_US"))
            let location = LocationStore(defaults: defaults, storedIn: file, usesGPS: false, reverseGeocode: { _, _ in nil })
            location.handleLocationUpdate(latitude: 38.72, longitude: -9.14, accuracy: 10, takenAt: Date(), approximate: false)
            #expect(!settings.readStored())
            #expect(!location.readStored())
            #expect(!defaults.dictionaryRepresentation().keys.contains { $0.hasPrefix("photopro") })

            try setLocked(false)
            #expect(settings.readStored())
            #expect(settings.timeFormat == .twentyFourHour)
            #expect(settings.eclipseYearsRange == 4)
            #expect(location.readStored())
            #expect(location.displayName == "Ponta Delgada")
            #expect(location.coordinateTimeZoneIdentifier == "Atlantic/Azores")
            #expect(location.savedLocations.map(\.name) == ["Sete Cidades"])
            // The fix was for the default place, so the app asks for a new one.
            #expect(location.isFixStale(now: Date()))

            // Changes are saved again, and reading once more does not undo them.
            settings.timeFormat = .twelveHour
            location.addSavedLocation(name: "Furnas", latitude: 37.77, longitude: -25.31)
            #expect(settings.readStored() && location.readStored())
            #expect(SettingsStore(defaults: defaults).timeFormat == .twelveHour)
            let relaunched = LocationStore(defaults: defaults, usesGPS: false, reverseGeocode: { _, _ in nil })
            #expect(relaunched.savedLocations.map(\.name) == ["Sete Cidades", "Furnas"])
        }
    }

    @Test func aNewInstallHasNothingLocked() throws {
        try withDefaults { defaults in
            let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).plist")
            #expect(SettingsStore(defaults: defaults, storedIn: file, locale: Locale(identifier: "en_US")).timeFormat == .twelveHour)
            #expect(defaults.data(forKey: storageKey) != nil)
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
