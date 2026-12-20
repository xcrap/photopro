import Foundation

private let goodWeatherScore = 70
private let maxForecastMatchHours = 2

private func clamp(_ value: Double, min: Double = 0, max: Double = 100) -> Double {
    Swift.max(min, Swift.min(max, value))
}

enum WeatherScoring {
    // MARK: - Individual Scoring Functions

    static func scoreWind(_ speedKmh: Double, ideal: Double, max: Double) -> Int {
        if speedKmh <= ideal { return 100 }
        if speedKmh >= max { return 0 }
        return Int((100 - ((speedKmh - ideal) / (max - ideal)) * 100).rounded())
    }

    static func scoreHighClouds(_ cloudCoverHigh: Int) -> Int {
        let idealCenter: Double = 55
        return Int(clamp(100 - abs(Double(cloudCoverHigh) - idealCenter) * 2).rounded())
    }

    static func scoreHumidity(_ relativeHumidity: Int) -> Int {
        let ideal: Double = 65
        let max: Double = 95
        let humidity = Double(relativeHumidity)
        if humidity <= ideal { return 100 }
        if humidity >= max { return 0 }
        return Int((100 - ((humidity - ideal) / (max - ideal)) * 100).rounded())
    }

    // MARK: - Profile Scoring

    static func scoreSunsetConditions(_ weather: HourlyWeather) -> (score: Int, windScore: Int, highCloudScore: Int, blockingCloudScore: Int) {
        let windScore = scoreWind(weather.windSpeed, ideal: 9, max: 14)
        let highCloudScore = scoreHighClouds(weather.cloudCoverHigh)
        let blockingCloudScore = 100 - Swift.max(weather.cloudCoverLow, weather.cloudCoverMid)

        let score = Int((Double(windScore) * 0.4 + Double(highCloudScore) * 0.3 + Double(blockingCloudScore) * 0.3).rounded())
        return (score, windScore, highCloudScore, blockingCloudScore)
    }

    /// Night profile. The moon sub-score is always included: when no illumination is passed,
    /// it is computed for the scored hour (ALGORITHM.md → "Weather Scoring").
    static func scoreNightConditions(_ weather: HourlyWeather, moonIllumination: Double? = nil) -> (score: Int, windScore: Int, clearSkyScore: Int, humidityScore: Int, moonScore: Int) {
        let windScore = scoreWind(weather.windSpeed, ideal: 8, max: 12)
        let clearSkyScore = 100 - weather.cloudCover
        let humidityScore = scoreHumidity(weather.humidity)
        let illumination = moonIllumination ?? MoonCalculator.illuminationPercent(at: weather.time)
        let moonScore = Int(clamp(100 - illumination).rounded())

        let score = Int((Double(windScore) * 0.3 + Double(clearSkyScore) * 0.4 + Double(humidityScore) * 0.15 + Double(moonScore) * 0.15).rounded())
        return (score, windScore, clearSkyScore, humidityScore, moonScore)
    }

    /// Clear-sky profile for eclipses and full moons (ALGORITHM.md → "Clear-sky profile"): cloud in
    /// any layer hurts and the Moon's brightness does not count.
    static func scoreClearSkyConditions(_ weather: HourlyWeather) -> (score: Int, clearSkyScore: Int, layersScore: Int, windScore: Int, humidityScore: Int) {
        let clearSkyScore = 100 - weather.cloudCover
        let layersScore = 100 - Swift.max(weather.cloudCoverLow, weather.cloudCoverMid, weather.cloudCoverHigh)
        let windScore = scoreWind(weather.windSpeed, ideal: 8, max: 12)
        let humidityScore = scoreHumidity(weather.humidity)

        let score = Int((Double(clearSkyScore) * 0.5 + Double(layersScore) * 0.2 + Double(windScore) * 0.2 + Double(humidityScore) * 0.1).rounded())
        return (score, clearSkyScore, layersScore, windScore, humidityScore)
    }

    // MARK: - Labels & Icons

    static func getScoreLabel(_ score: Int) -> String {
        if score >= 85 { return "Excellent" }
        if score >= goodWeatherScore { return "Good" }
        if score >= 50 { return "Fair" }
        return "Poor"
    }

    static func getScoreIcon(_ score: Int) -> String {
        if score >= 85 { return "sun.max.fill" }
        if score >= goodWeatherScore { return "cloud.sun.fill" }
        if score >= 50 { return "cloud.fill" }
        return "cloud.fog.fill"
    }

    // MARK: - Summaries

    static func summarizeSunset(windScore: Int, highCloudScore: Int, blockingCloudScore: Int) -> String {
        if blockingCloudScore < 45 { return "Lower clouds may block sunset color" }
        if highCloudScore >= 75 && windScore >= 70 && blockingCloudScore >= 70 { return "Light wind and high clouds favor sunset color" }
        if windScore < 50 { return "Wind may shake a long lens" }
        return "Mixed sunset conditions"
    }

    static func summarizeNight(clearSkyScore: Int, windScore: Int, humidityScore: Int) -> String {
        if clearSkyScore < 55 { return "Clouds likely limit night visibility" }
        if windScore < 55 { return "Wind may blur long exposures" }
        if humidityScore < 50 { return "Humidity may reduce sharpness" }
        if clearSkyScore < 80 { return "Look for gaps in the clouds" }
        return "Mostly clear with light wind"
    }

    static func summarizeClearSky(clearSkyScore: Int, layersScore: Int, windScore: Int, humidityScore: Int) -> String {
        if clearSkyScore < 55 || layersScore < 55 { return "Clouds may hide the view" }
        if windScore < 55 { return "Wind may shake a long lens" }
        if humidityScore < 50 { return "Humidity may add haze" }
        if clearSkyScore < 80 { return "Look for gaps in the clouds" }
        return "Clear sky with light wind"
    }

    // MARK: - Full Scoring

    static func scoreWeatherConditions(profile: WeatherProfile, weather: HourlyWeather, moonIllumination: Double? = nil) -> ScoredConditions {
        if profile == .clearSky {
            let (score, clearSkyScore, layersScore, windScore, humidityScore) = scoreClearSkyConditions(weather)
            return ScoredConditions(
                profile: .clearSky,
                score: score,
                windScore: windScore,
                cloudScore: clearSkyScore,
                humidityScore: humidityScore,
                moonScore: 0,
                rating: getScoreLabel(score),
                summary: summarizeClearSky(clearSkyScore: clearSkyScore, layersScore: layersScore, windScore: windScore, humidityScore: humidityScore),
                breakdown: [
                    ScoreComponent(label: "Clear sky", value: clearSkyScore),
                    ScoreComponent(label: "All layers clear", value: layersScore),
                    ScoreComponent(label: "Wind", value: windScore),
                    ScoreComponent(label: "Humidity", value: humidityScore),
                ],
                windSpeed: weather.windSpeed,
                cloudCover: weather.cloudCover,
                humidity: weather.humidity
            )
        }
        if profile == .sunset {
            let (score, windScore, highCloudScore, blockingCloudScore) = scoreSunsetConditions(weather)
            return ScoredConditions(
                profile: .sunset,
                score: score,
                windScore: windScore,
                cloudScore: highCloudScore,
                humidityScore: 0,
                moonScore: 0,
                rating: getScoreLabel(score),
                summary: summarizeSunset(windScore: windScore, highCloudScore: highCloudScore, blockingCloudScore: blockingCloudScore),
                breakdown: [
                    ScoreComponent(label: "Wind", value: windScore),
                    ScoreComponent(label: "High clouds", value: highCloudScore),
                    ScoreComponent(label: "Low/mid clear", value: blockingCloudScore),
                ],
                windSpeed: weather.windSpeed,
                cloudCover: weather.cloudCover,
                humidity: weather.humidity
            )
        } else {
            let (score, windScore, clearSkyScore, humidityScore, moonScore) = scoreNightConditions(weather, moonIllumination: moonIllumination)
            return ScoredConditions(
                profile: .night,
                score: score,
                windScore: windScore,
                cloudScore: clearSkyScore,
                humidityScore: humidityScore,
                moonScore: moonScore,
                rating: getScoreLabel(score),
                summary: summarizeNight(clearSkyScore: clearSkyScore, windScore: windScore, humidityScore: humidityScore),
                breakdown: [
                    ScoreComponent(label: "Clear sky", value: clearSkyScore),
                    ScoreComponent(label: "Wind", value: windScore),
                    ScoreComponent(label: "Humidity", value: humidityScore),
                    ScoreComponent(label: "Moon darkness", value: moonScore),
                ],
                windSpeed: weather.windSpeed,
                cloudCover: weather.cloudCover,
                humidity: weather.humidity
            )
        }
    }

    // MARK: - Forecast Matching

    /// The forecast hour closest to `targetTime`, if within 2 hours.
    static func findClosestForecastHour(forecast: WeatherForecast, targetTime: Date) -> HourlyWeather? {
        let target = targetTime.timeIntervalSince1970
        var bestIndex: Int?
        var bestDiff: TimeInterval = .infinity

        for index in 0..<forecast.hourly.count {
            let diff = abs(forecast.hourly.time[index] - target)
            if diff < bestDiff {
                bestDiff = diff
                bestIndex = index
            }
        }

        guard let bestIndex, bestDiff <= Double(maxForecastMatchHours) * 3600 else { return nil }
        return forecast.point(at: bestIndex)
    }

    static func getScoreForTime(forecast: WeatherForecast, time: Date, profile: WeatherProfile, moonIllumination: Double? = nil) -> ScoredConditions? {
        guard let weather = findClosestForecastHour(forecast: forecast, targetTime: time) else { return nil }
        if profile == .night && !isDark(at: weather.time, in: forecast) { return nil }
        return scoreWeatherConditions(profile: profile, weather: weather, moonIllumination: moonIllumination)
    }

    /// A meteor shower can peak in broad daylight locally. Use only a forecast
    /// hour with the Sun below civil twilight while the shower is active.
    static func nightNearPeak(forecast: WeatherForecast, shower: MeteorShowerEvent, now: Date, zone: TimeZone) -> HourlyWeather? {
        let peak = shower.peakDate
        return darkHour(
            near: peak, from: max(shower.startDate, peak.addingTimeInterval(-12 * 3600)),
            to: min(shower.endDate, peak.addingTimeInterval(12 * 3600)), forecast: forecast, now: now, zone: zone
        )
    }

    /// A comet's nominal peak instant can be daytime locally too: the dark hour nearest it within 12 hours.
    static func nightNearPeak(forecast: WeatherForecast, comet: CometEvent, now: Date, zone: TimeZone) -> HourlyWeather? {
        let peak = comet.peakDate
        return darkHour(
            near: peak, from: peak.addingTimeInterval(-12 * 3600),
            to: peak.addingTimeInterval(12 * 3600), forecast: forecast, now: now, zone: zone
        )
    }

    /// The forecast hour in `[start, end]` nearest `peak`, not before the current hour, with the Sun
    /// at or below −6°.
    private static func darkHour(
        near peak: Date, from start: Date, to end: Date, forecast: WeatherForecast, now: Date, zone: TimeZone
    ) -> HourlyWeather? {
        let cutoff = AstroDateHelper.calendar(for: zone).dateInterval(of: .hour, for: now)?.start ?? now
        let earliest = max(cutoff, start)
        guard earliest <= end else { return nil }
        var best: HourlyWeather?
        for index in 0..<forecast.hourly.count {
            let time = Date(timeIntervalSince1970: forecast.hourly.time[index])
            guard time >= earliest, time <= end else { continue }
            if let best, abs(time.timeIntervalSince(peak)) >= abs(best.time.timeIntervalSince(peak)) { continue }
            if isDark(at: time, in: forecast) {
                best = forecast.point(at: index)
            }
        }
        return best
    }

    /// Dusk and dawn can disappear on different days as white nights begin or end.
    /// Even inside a fallback time range, check the Sun at the forecast instant.
    private static func isDark(at time: Date, in forecast: WeatherForecast) -> Bool {
        SunCalculator.getSunPosition(date: time, lat: forecast.latitude, lon: forecast.longitude).altitude <= -6
    }

    // MARK: - Daily Photo Scores

    /// Candidate windows for local date `day` (ALGORITHM.md → "Daily photo score"), from the real
    /// sun times of that date at the forecast's coordinates in the location time zone.
    /// - Sunset: `sunset − 90 min ≤ h ≤ sunset + 60 min` (none without a sunset).
    /// - Night: `dusk(D) ≤ h < dawn(D + 1)`. Without dusk: 18:00 if the noon sun is below −6°
    ///   (deep polar night), otherwise none (white night). Without dawn(D + 1): until 06:00 D + 1.
    ///   These are search bounds only. Each night hour must also pass `isDark`.
    static func candidateWindows(
        day: Date, latitude: Double, longitude: Double, timeZone: TimeZone
    ) -> (sunset: ClosedRange<Date>?, night: Range<Date>?) {
        let calendar = AstroDateHelper.calendar(for: timeZone)
        let dayStart = AstroDateHelper.localMidnight(for: day, in: timeZone)
        let nextDay = AstroDateHelper.addDays(1, to: dayStart, in: timeZone)

        let today = SunCalculator.getSunTimes(date: dayStart, lat: latitude, lon: longitude, timeZone: timeZone)
        let tomorrow = SunCalculator.getSunTimes(date: nextDay, lat: latitude, lon: longitude, timeZone: timeZone)

        let sunsetWindow = today.sunset.map {
            $0.addingTimeInterval(-90 * 60)...$0.addingTimeInterval(60 * 60)
        }

        let nightStart: Date?
        if let dusk = today.dusk {
            nightStart = dusk
        } else {
            let noon = today.solarNoon ?? AstroDateHelper.localNoon(for: dayStart, in: timeZone)
            let noonAltitude = SunCalculator.getSunPosition(date: noon, lat: latitude, lon: longitude).altitude
            nightStart = noonAltitude < -6
                ? calendar.date(bySettingHour: 18, minute: 0, second: 0, of: dayStart)
                : nil
        }
        let nightEnd = tomorrow.dawn ?? calendar.date(bySettingHour: 6, minute: 0, second: 0, of: nextDay)

        var nightWindow: Range<Date>?
        if let nightStart, let nightEnd, nightStart < nightEnd {
            nightWindow = nightStart..<nightEnd
        }
        return (sunsetWindow, nightWindow)
    }

    /// Keep a winner per profile and the overall winner for the dashboard. The location's
    /// resolved zone takes precedence over a zone inferred from the forecast grid.
    static func buildDailyPhotoScores(
        _ forecast: WeatherForecast, now: Date = Date(), timeZone resolvedZone: TimeZone? = nil
    ) -> [DailyPhotoScore] {
        let timeZone = resolvedZone ?? forecast.timeZone
        let calendar = AstroDateHelper.calendar(for: timeZone)
        let currentHour = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        let points = forecast.points.filter { $0.time >= currentHour }.sorted { $0.time < $1.time }
        guard let first = points.first else { return [] }
        let byTime = Dictionary(points.map { ($0.time, $0) }, uniquingKeysWith: { first, _ in first })

        // Never substitute the nearest hour for a missing trend observation.
        func bestWindow(_ profile: WeatherProfile, contains: (Date) -> Bool) -> PhotoWindow? {
            var best: (time: Date, conditions: ScoredConditions)?
            for point in points where contains(point.time) {
                if profile == .night && !isDark(at: point.time, in: forecast) { continue }
                let score = scoreWeatherConditions(profile: profile, weather: point)
                if score.score > (best?.conditions.score ?? -1) {
                    best = (point.time, score)
                }
            }
            guard let best else { return nil }
            let delta = byTime[best.time.addingTimeInterval(24 * 3600)].flatMap { point -> Int? in
                if profile == .night && !isDark(at: point.time, in: forecast) { return nil }
                return scoreWeatherConditions(profile: profile, weather: point).score - best.conditions.score
            }
            return PhotoWindow(bestTime: best.time, conditions: best.conditions, trendDelta: delta)
        }

        // Include the previous evening for the remaining hours of an overnight shoot.
        let firstDate = calendar.startOfDay(for: first.time)
        let previous = AstroDateHelper.addDays(-1, to: firstDate, in: timeZone)
        var days = [calendar.startOfDay(for: previous)]
        for point in points {
            let start = calendar.startOfDay(for: point.time)
            if days.last != start { days.append(start) }
        }

        var results: [DailyPhotoScore] = []
        for day in days {
            guard results.count < 7 else { break }
            let ranges = candidateWindows(
                day: day, latitude: forecast.latitude, longitude: forecast.longitude, timeZone: timeZone
            )
            let sunset = ranges.sunset.flatMap { bestWindow(.sunset, contains: $0.contains) }
            let night = ranges.night.flatMap { bestWindow(.night, contains: $0.contains) }
            // Preserve the original tie break: earliest hour, then sunset for an exact tie.
            let ranked = [sunset, night].compactMap { $0 }.sorted {
                if $0.score != $1.score { return $0.score > $1.score }
                if $0.bestTime != $1.bestTime { return $0.bestTime < $1.bestTime }
                return $0.profile == .sunset && $1.profile == .night
            }
            guard let best = ranked.first else { continue }
            results.append(DailyPhotoScore(
                date: Formatting.string(from: day, pattern: "yyyy-MM-dd", timeZone: timeZone),
                displayDate: day,
                best: best,
                alternate: ranked.dropFirst().first
            ))
        }

        return results
    }

    static func isGoodWeather(_ score: Int) -> Bool {
        score >= goodWeatherScore
    }
}
