import Foundation
import Testing
@testable import PhotoPro

struct ScoringPresetTests {
    private let morning = ISODate.parse("2026-12-22T14:00:00Z")!
    private let zone = TimeZone(identifier: "America/New_York")!

    private func sample() -> WeatherForecast {
        let start = AstroDateHelper.localMidnight(for: morning, in: zone)
        let hours = 0..<72
        let zero = hours.map { _ in 0 }
        return WeatherForecast(
            latitude: 40.713, longitude: -74.006, timezone: zone.identifier,
            hourly: .init(time: hours.map { start.timeIntervalSince1970 + 3600 * Double($0) },
                          windSpeed10m: hours.map { _ in 5 }, cloudCover: zero, cloudCoverLow: zero,
                          cloudCoverMid: zero, cloudCoverHigh: zero, relativeHumidity2m: hours.map { _ in 60 }),
            fetchedAt: morning.timeIntervalSince1970
        )
    }

    @Test func slidersKeepTheTotalAtOneHundred() {
        for profile in WeatherProfile.allCases {
            var rule = ScoringRules.standard[profile]
            for factor in rule.factors {
                for value in [100, 0, 3, 5, 59, 99, 100, 42] {
                    rule = rule.setting(factor, to: value)
                    #expect(rule.isValid(for: profile))
                    #expect(rule.weights[factor] == value)
                }
            }
        }
        let rule = ScoreRule.sun.setting(.wind, to: 40)
        #expect(rule.weights == [.lowerClouds: 40, .highClouds: 20, .wind: 40])
    }

    @Test func sunsetUsesTheLiveSunriseRuleAndKeepsItsOwnSettings() throws {
        var rules = ScoringRules.standard
        rules.sunset.idealHighCloud = 0
        rules.sunset.rainPenalty = 0
        let separate = rules.sunset
        var hour = sample().point(at: 0)
        hour.precipitation = 1
        func sunset() -> ScoredConditions {
            WeatherScoring.scoreWeatherConditions(profile: .sunset, weather: hour, rules: rules)
        }
        #expect(sunset().score == 100)
        rules.sunsetUsesSunrise = true
        #expect(sunset().profile == .sunset && sunset().score == 48)
        rules.sunrise = rules.sunrise.setting(.wind, to: 100)
        rules.sunrise.idealWind = 0
        rules.sunrise.maxWind = 10
        rules.sunrise.rainPenalty = 10
        #expect(sunset().score == 45)
        #expect(sunset().customRule == rules.sunrise)
        #expect(rules.night == .night && rules.clearSky == .clearSky)
        let data = try JSONEncoder().encode(rules)
        rules = try JSONDecoder().decode(ScoringRules.self, from: data)
        #expect(rules.sunsetUsesSunrise && sunset().score == 45)
        rules.sunsetUsesSunrise = false
        #expect(rules.sunset == separate && sunset().score == 100)
        var old = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        old.removeValue(forKey: "sunsetUsesSunrise")
        let prior = try JSONDecoder().decode(ScoringRules.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(prior == rules)
    }

    @Test func linkedSunsetUsesItsOwnWeatherAndLocalTime() throws {
        var data = sample()
        let afternoon = data.hourly.time.map { time in
            let local = AstroDateHelper.calendar(for: zone).component(.hour, from: Date(timeIntervalSince1970: time))
            return (14...18).contains(local) ? 80 : 10
        }
        data.hourly.cloudCover = afternoon
        data.hourly.cloudCoverLow = afternoon
        var rules = ScoringRules.standard
        rules.sunrise = rules.sunrise.setting(.lowerClouds, to: 100)
        rules.sunsetUsesSunrise = true
        let day = try #require(WeatherScoring.buildDailyPhotoScores(data, now: morning, timeZone: zone, rules: rules).dropFirst().first)
        let sunrise = try #require(day.windows.first { $0.profile == .sunrise })
        let sunset = try #require(day.windows.first { $0.profile == .sunset })
        #expect(sunrise.score == 90 && sunset.score == 20)
        #expect(sunrise.bestTime < sunset.bestTime)
        #expect(AstroDateHelper.isSameDay(sunrise.bestTime, sunset.bestTime, in: zone))
    }

    @Test func scoresAndLimitsFollowOnlyTheEditedProfile() {
        var rules = ScoringRules.standard
        var hour = sample().point(at: 0)
        func score(_ profile: WeatherProfile) -> Int {
            WeatherScoring.scoreWeatherConditions(profile: profile, weather: hour, moonlight: 100, rules: rules).score
        }
        rules.sunrise.idealHighCloud = 0
        #expect(score(.sunrise) == 100)
        #expect(score(.sunset) == 70)
        rules.sunset = rules.sunset.setting(.wind, to: 100)
        rules.sunset.idealWind = 0
        rules.sunset.maxWind = 10
        #expect(score(.sunset) == 50)
        hour.precipitation = 1
        #expect(score(.sunset) == 34)
        rules.sunset.rainPenalty = 0
        #expect(score(.sunset) == 50)
        hour.precipitation = nil
        rules.night = rules.night.setting(.wind, to: 100)
        #expect(score(.night) == 50)
        rules.night.limitMoon = false
        #expect(score(.night) == 100)
        hour.cloudCover = 100
        hour.cloudCoverLow = 100
        #expect(score(.night) == 20)
        rules.night.limitClouds = false
        #expect(score(.night) == 100)
        rules.clearSky = rules.clearSky.setting(.wind, to: 100)
        #expect(score(.clearSky) == 30)
        rules.clearSky.limitClouds = false
        #expect(score(.clearSky) == 100)
        let view = WeatherScoring.scoreWeatherConditions(profile: .clearSky, weather: hour, rules: rules)
        #expect(view.summary == "Conditions match your preferences")
        #expect(view.breakdown.first { $0.label == "Wind" }?.weight == 100)
    }

    @Test @MainActor func theLibrarySurvivesEditsRelaunchAndRemoval() throws {
        let suite = "ScoringPresets.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data(#"{"timeFormat":"24h","eclipseYearsRange":4}"#.utf8), forKey: "photopro-settings")
        let settings = SettingsStore(defaults: defaults)
        #expect(settings.activePreset == .standard)
        var first = ScoringPreset(name: "Coast")
        first.rules.sunset.idealHighCloud = 0
        #expect(settings.savePreset(first, activate: true))
        var second = ScoringPreset(name: "  Mountains  ", rules: first.rules)
        second.rules.nightHours = 1
        #expect(settings.savePreset(second, activate: false))
        #expect(settings.scoringPresets.last?.name == "Mountains")
        #expect(settings.activePreset == first)
        first.name = "Shore"
        first.rules.sunrise.rainPenalty = 0
        #expect(settings.savePreset(first, activate: false))
        var renamed = ScoringPreset.standard
        renamed.name = "Renamed"
        #expect(!settings.savePreset(renamed, activate: true))
        for name in [" ", " photopro", "ShOrE ", String(repeating: "x", count: 41)] {
            #expect(!settings.savePreset(ScoringPreset(name: name), activate: true))
        }
        var invalid = ScoringPreset(name: "Invalid")
        invalid.rules.nightHours = 0
        #expect(!settings.savePreset(invalid, activate: true))
        let restored = SettingsStore(defaults: defaults)
        #expect(restored.activePreset == first)
        #expect(restored.scoringPresets.count == 2)
        #expect(restored.timeFormat == .twentyFourHour)
        #expect(restored.eclipseYearsRange == 4)
        restored.selectPreset(second)
        #expect(restored.activePreset.rules.nightHours == 1)
        restored.deletePreset(first)
        #expect(restored.activePreset.id == second.id)
        restored.deletePreset(second)
        let final = SettingsStore(defaults: defaults)
        #expect(final.activePreset == .standard && final.scoringPresets.isEmpty)
    }

    @Test @MainActor func editingAndResettingPhotoProPreservesItsIdentityAndOtherPresets() throws {
        let suite = "ScoringPresets.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SettingsStore(defaults: defaults)
        var edited = settings.defaultPreset
        edited.rules.sunsetUsesSunrise = true
        edited.rules.sunrise.idealHighCloud = 0
        edited.rules.sunset.rainPenalty = 0
        edited.rules.nightHours = 1
        edited.rules.night.limitMoon = false
        edited.rules.clearSky.limitClouds = false
        #expect(settings.savePreset(edited, activate: false))
        #expect(settings.activePreset == edited)
        #expect(settings.scoringPresets.isEmpty)
        #expect(ScoringPreset.standard.rules == .standard)
        settings.deletePreset(edited)
        let restored = SettingsStore(defaults: defaults)
        #expect(restored.activePreset == edited)
        let location = LocationStore(defaults: defaults, usesGPS: false)
        let widget = WidgetPlace(location: location, settings: restored)
        #expect(widget.rules == edited.rules)
        #expect(LightSnapshot(place: widget, forecast: sample(), at: morning).sunset == 100)
        #expect(AlertStore.Context(location: location, settings: restored).rules == edited.rules)

        let copy = ScoringPreset(name: "Coast", rules: restored.defaultPreset.rules)
        #expect(restored.savePreset(copy, activate: true))
        restored.resetDefaultPreset()
        #expect(restored.activePreset == copy && restored.scoringPresets == [copy])
        #expect(restored.defaultPreset == .standard)
        #expect(restored.savePreset(edited, activate: false))
        #expect(restored.activePreset == copy)
        restored.deletePreset(copy)
        #expect(restored.activePreset == edited)
        restored.resetDefaultPreset()
        #expect(restored.activePreset == .standard)
        let reset = WidgetPlace(location: location, settings: restored)
        #expect(reset.scoringRules == nil)
        #expect(LightSnapshot(place: reset, forecast: sample(), at: morning).sunset == 70)
        #expect(AlertStore.Context(location: location, settings: restored).rules == .standard)
        #expect(SettingsStore(defaults: defaults).defaultPreset == .standard)
    }

    @Test @MainActor func aDamagedPresetDoesNotLoseTheOtherSettings() throws {
        let suite = "ScoringPresets.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let valid = ScoringPreset(name: "Coast")
        var broken = ScoringPreset(name: "Invalid")
        broken.rules.night.maxWind = 0
        let objects = try JSONSerialization.jsonObject(with: JSONEncoder().encode([broken, valid])) as! [Any]
        let payload: [String: Any] = ["eclipseYearsRange": 5, "selectedPresetID": broken.id, "presets": [["bad": true]] + objects,
                                      "defaultRules": try JSONSerialization.jsonObject(with: JSONEncoder().encode(broken.rules))]
        defaults.set(try JSONSerialization.data(withJSONObject: payload), forKey: "photopro-settings")
        let restored = SettingsStore(defaults: defaults)
        #expect(restored.activePreset == .standard)
        #expect(restored.eclipseYearsRange == 5)
        #expect(restored.scoringPresets == [valid])
    }

    @Test @MainActor func cachedForecastEventsWidgetsAndAlertsUseTheSameRules() throws {
        let suite = "ScoringPresets.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let forecast = sample()
        let settings = SettingsStore(defaults: defaults)
        let store = WeatherStore(defaults: defaults)
        ForecastCache(defaults: defaults).save(forecast, now: morning)
        store.prepare(latitude: forecast.latitude, longitude: forecast.longitude, timeZone: zone, now: morning)
        func window(_ profile: WeatherProfile) -> PhotoWindow? {
            store.dailyScores.first?.windows.first { $0.profile == profile }
        }
        #expect(window(.sunset)?.score == 70)
        let original = try #require(window(.night))
        #expect(original.end.timeIntervalSince(original.bestTime) == 3 * 3600)
        var preset = ScoringPreset(name: "Clear")
        preset.rules.sunrise.idealHighCloud = 0
        preset.rules.sunsetUsesSunrise = true
        preset.rules.nightHours = 1
        #expect(settings.savePreset(preset, activate: true))
        store.useRules(settings.activePreset.rules, now: morning)
        let custom = try #require(window(.night))
        #expect(custom.end.timeIntervalSince(custom.bestTime) == 3600)
        #expect(window(.sunset)?.score == 100)
        #expect(store.getScoreForTime(morning, profile: .sunset)?.score == 100)
        #expect(store.forecast?.fetchedAt == forecast.fetchedAt)

        let data = WidgetData(defaults: defaults)
        var place = WidgetPlace(name: "New York", latitude: forecast.latitude, longitude: forecast.longitude,
                                timeZoneIdentifier: zone.identifier, timeFormat: .twentyFourHour)
        #expect(data.publish(place, forecast: forecast))
        #expect(LightSnapshot(place: place, forecast: forecast, at: morning).sunset == 70)
        place.scoringRules = settings.activePreset.rules
        #expect(data.publish(place, forecast: forecast))
        let saved = try #require(data.place)
        #expect(LightSnapshot(place: saved, forecast: forecast, at: morning).sunset == 100)
        let watched = AlertPlace(name: place.name, latitude: place.latitude, longitude: place.longitude,
                                 timeZoneIdentifier: place.timeZoneIdentifier, forecast: forecast)
        func plan(_ rules: ScoringRules) -> [PlannedAlert] {
            AlertPlanner.goodLight(places: [watched], minimumScore: 95, format: .twentyFourHour, now: morning, rules: rules)
        }
        #expect(!plan(.standard).contains { $0.title.hasPrefix("Sunset") })
        #expect(plan(saved.rules).contains { $0.title == "Sunset scores 100" })
        store.useRules(.standard, now: morning)
        #expect(window(.sunset)?.score == 70)
    }
}
