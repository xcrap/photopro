import Foundation
import SunCalc

private let goodWeatherScore = 70
private let maxForecastMatchHours = 2
private let maxDays = 7

/// Gusts usually reach about twice the mean wind over land. They count once they pass this multiple.
private let gustRatio = 2.5
/// The hours a night score covers: a single clear hour does not make a good night.
private let nightHours = 3

/// mm in an hour: from here rain leads the summary, and the score cannot reach Good.
private let rainWarning = 1.0
private let lightRain = 0.2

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

    /// The mean wind, or a gust's equivalent when the gusts are unusually strong for it.
    static func effectiveWind(_ weather: HourlyWeather) -> Double {
        max(weather.windSpeed, (weather.windGusts ?? 0) / gustRatio)
    }

    /// The share of the score that rain or snow leaves: all of it when dry or unknown, 20% from 2.5 mm.
    static func rainFactor(_ precipitation: Double?) -> Double {
        1 - 0.32 * clamp(precipitation ?? 0, max: 2.5)
    }

    /// The share of the Moon's light that counts: none until moonrise, all of it from 10° up.
    static func moonlightShare(at time: Date, place: HourlyWeather.Place?) -> Double {
        guard let place else { return 1 }
        let moon = SunCalc.getMoonPosition(timeAndDate: time, latitude: place.latitude, longitude: place.longitude)
        return clamp(moon.upperLimbAltitude * 180 / .pi / 10, max: 1)
    }

    /// The Moon's light in percent of that of a full Moon 10° up or higher.
    static func moonlight(at time: Date, place: HourlyWeather.Place?, illumination: Double? = nil) -> Double {
        (illumination ?? MoonCalculator.illuminationPercent(at: time)) * moonlightShare(at: time, place: place)
    }

    /// A weighted sum lets calm, dry air outvote a blocked or moonlit sky. `ceiling` is the most the sky allows.
    private static func total(_ weighted: Double, ceiling: Double = 100, _ weather: HourlyWeather) -> Int {
        Int((min(weighted, ceiling) * rainFactor(weather.precipitation)).rounded())
    }

    // MARK: - Profile Scoring

    /// Sunrises and sunsets. The sky decides and wind only takes the edge off. The weights alone keep a
    /// blocked sky below Good, so there is no cloud ceiling here.
    static func scoreSunsetConditions(_ weather: HourlyWeather) -> (score: Int, windScore: Int, highCloudScore: Int, blockingCloudScore: Int) {
        let windScore = scoreWind(effectiveWind(weather), ideal: 10, max: 40)
        let highCloudScore = scoreHighClouds(weather.cloudCoverHigh)
        let blockingCloudScore = 100 - Swift.max(weather.cloudCoverLow, weather.cloudCoverMid)

        let score = total(
            Double(blockingCloudScore) * 0.6 + Double(highCloudScore) * 0.3 + Double(windScore) * 0.1, weather
        )
        return (score, windScore, highCloudScore, blockingCloudScore)
    }

    /// Night profile. The Moon always counts: when no `moonlight` is passed, it is computed for the
    /// scored time. Only a Moon above the horizon counts, and a bright one limits the score as clouds
    /// do (ALGORITHM.md → "Night profile").
    static func scoreNightConditions(_ weather: HourlyWeather, moonlight: Double? = nil) -> (score: Int, windScore: Int, clearSkyScore: Int, humidityScore: Int, moonScore: Int) {
        let windScore = scoreWind(effectiveWind(weather), ideal: 8, max: 12)
        let clearSkyScore = 100 - weather.cloudCover
        let humidityScore = scoreHumidity(weather.humidity)
        let moonlight = moonlight ?? Self.moonlight(at: weather.time, place: weather.place)
        let moonScore = Int(clamp(100 - moonlight).rounded())

        let score = total(
            Double(windScore) * 0.3 + Double(clearSkyScore) * 0.4 + Double(humidityScore) * 0.15 + Double(moonScore) * 0.15,
            ceiling: min(100, 20 + 0.9 * Double(clearSkyScore)) * (0.5 + 0.005 * Double(moonScore)), weather
        )
        return (score, windScore, clearSkyScore, humidityScore, moonScore)
    }

    /// Clear-sky profile for eclipses and full moons (ALGORITHM.md → "Clear-sky profile"): cloud in
    /// any layer hurts and the Moon's brightness does not count.
    static func scoreClearSkyConditions(_ weather: HourlyWeather) -> (score: Int, clearSkyScore: Int, layersScore: Int, windScore: Int, humidityScore: Int) {
        let clearSkyScore = 100 - weather.cloudCover
        let layersScore = 100 - Swift.max(weather.cloudCoverLow, weather.cloudCoverMid, weather.cloudCoverHigh)
        let windScore = scoreWind(effectiveWind(weather), ideal: 8, max: 12)
        let humidityScore = scoreHumidity(weather.humidity)

        let score = total(
            Double(clearSkyScore) * 0.5 + Double(layersScore) * 0.2 + Double(windScore) * 0.2 + Double(humidityScore) * 0.1,
            ceiling: 100 - 0.7 * Double(100 - Swift.min(clearSkyScore, layersScore)), weather
        )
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

    /// What helps a good sunrise or sunset, or what takes the most points off it.
    static func summarizeSunset(
        _ profile: WeatherProfile = .sunset, windScore: Int, highCloudScore: Int, blockingCloudScore: Int, highCloud: Int,
        precipitation: Double?
    ) -> String {
        let rain = precipitation ?? 0
        let event = profile.rawValue
        if rain >= rainWarning { return "Rain or snow may spoil the shoot" }
        if blockingCloudScore < 45 { return "Lower clouds may block \(event) color" }
        if rain >= lightRain { return "Light rain or snow is possible" }
        let blocked = 0.6 * Double(100 - blockingCloudScore)
        let colorless = 0.3 * Double(100 - highCloudScore)
        let windy = 0.1 * Double(100 - windScore)
        let lost = blocked + colorless + windy
        if windScore < 50 && windy > max(blocked, colorless) { return "Wind may shake a long lens" }
        if (highCloudScore >= 75 && blockingCloudScore >= 70 && lost <= 30) || lost <= 15 {
            return windScore >= 70 ? "Light wind and high clouds favor \(event) color" : "High clouds favor \(event) color"
        }
        if highCloud <= 15 && blockingCloudScore >= 85 { return "Clear sky with little \(event) color" }
        if blocked >= colorless { return "Lower clouds may hide some \(event) color" }
        return highCloud < 55 ? "Few high clouds to catch \(event) color" : "Dense high clouds may mute \(event) color"
    }

    static func summarizeNight(clearSkyScore: Int, windScore: Int, humidityScore: Int, moonScore: Int = 100, precipitation: Double? = nil) -> String {
        let rain = precipitation ?? 0
        if rain >= rainWarning { return "Rain or snow may spoil the shoot" }
        if clearSkyScore < 55 { return "Clouds likely limit night visibility" }
        if moonScore < 50 { return "Bright moonlight hides the fainter stars" }
        if windScore < 55 { return "Wind may blur long exposures" }
        if humidityScore < 50 { return "Humidity may reduce sharpness" }
        if rain >= lightRain { return "Light rain or snow is possible" }
        if clearSkyScore < 80 { return "Look for gaps in the clouds" }
        return "Mostly clear with light wind"
    }

    static func summarizeClearSky(clearSkyScore: Int, layersScore: Int, windScore: Int, humidityScore: Int, precipitation: Double?) -> String {
        let rain = precipitation ?? 0
        if rain >= rainWarning { return "Rain or snow may spoil the shoot" }
        if clearSkyScore < 55 || layersScore < 55 { return "Clouds may hide the view" }
        if windScore < 55 { return "Wind may shake a long lens" }
        if humidityScore < 50 { return "Humidity may add haze" }
        if rain >= lightRain { return "Light rain or snow is possible" }
        if clearSkyScore < 80 { return "Look for gaps in the clouds" }
        return "Clear sky with light wind"
    }

    // MARK: - Full Scoring

    static func scoreWeatherConditions(profile: WeatherProfile, weather: HourlyWeather, moonlight: Double? = nil) -> ScoredConditions {
        let rain = weather.precipitation
        let dry = rain.map { ScoreComponent(label: "Dry weather", value: Int((rainFactor($0) * 100).rounded())) }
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
                summary: summarizeClearSky(clearSkyScore: clearSkyScore, layersScore: layersScore, windScore: windScore, humidityScore: humidityScore, precipitation: rain),
                breakdown: [
                    ScoreComponent(label: "Clear sky", value: clearSkyScore),
                    ScoreComponent(label: "All layers clear", value: layersScore),
                    ScoreComponent(label: "Wind", value: windScore),
                    ScoreComponent(label: "Humidity", value: humidityScore),
                    dry,
                ].compactMap { $0 },
                windSpeed: weather.windSpeed,
                windGusts: weather.windGusts,
                cloudCover: weather.cloudCover,
                humidity: weather.humidity,
                precipitation: rain
            )
        }
        if profile.isSunEvent {
            let (score, windScore, highCloudScore, blockingCloudScore) = scoreSunsetConditions(weather)
            return ScoredConditions(
                profile: profile,
                score: score,
                windScore: windScore,
                cloudScore: highCloudScore,
                humidityScore: 0,
                moonScore: 0,
                rating: getScoreLabel(score),
                summary: summarizeSunset(profile, windScore: windScore, highCloudScore: highCloudScore, blockingCloudScore: blockingCloudScore,
                                         highCloud: weather.cloudCoverHigh, precipitation: rain),
                breakdown: [
                    ScoreComponent(label: "Low/mid clear", value: blockingCloudScore),
                    ScoreComponent(label: "High clouds", value: highCloudScore),
                    ScoreComponent(label: "Wind", value: windScore),
                    dry,
                ].compactMap { $0 },
                windSpeed: weather.windSpeed,
                windGusts: weather.windGusts,
                cloudCover: weather.cloudCover,
                humidity: weather.humidity,
                precipitation: rain
            )
        } else {
            let (score, windScore, clearSkyScore, humidityScore, moonScore) = scoreNightConditions(weather, moonlight: moonlight)
            return ScoredConditions(
                profile: .night,
                score: score,
                windScore: windScore,
                cloudScore: clearSkyScore,
                humidityScore: humidityScore,
                moonScore: moonScore,
                rating: getScoreLabel(score),
                summary: summarizeNight(clearSkyScore: clearSkyScore, windScore: windScore, humidityScore: humidityScore, moonScore: moonScore, precipitation: rain),
                breakdown: [
                    ScoreComponent(label: "Clear sky", value: clearSkyScore),
                    ScoreComponent(label: "Wind", value: windScore),
                    ScoreComponent(label: "Humidity", value: humidityScore),
                    ScoreComponent(label: "Moon darkness", value: moonScore),
                    dry,
                ].compactMap { $0 },
                windSpeed: weather.windSpeed,
                windGusts: weather.windGusts,
                cloudCover: weather.cloudCover,
                humidity: weather.humidity,
                precipitation: rain
            )
        }
    }

    // MARK: - Forecast Matching

    /// The weather at `time` itself (ALGORITHM.md → "Weather at a moment"): wind, clouds and humidity
    /// between the forecast hours on either side, and the gusts and rain of the hour that contains it.
    /// Where one of the two hours is missing, the closest one within 2 hours.
    static func weather(at time: Date, in forecast: WeatherForecast) -> HourlyWeather? {
        let hours = forecast.hourly.time, target = time.timeIntervalSince1970
        var earlier: Int?, later: Int?
        for index in 0..<forecast.hourly.count {
            if hours[index] <= target {
                if earlier.map({ hours[$0] < hours[index] }) ?? true { earlier = index }
            } else if later.map({ hours[$0] > hours[index] }) ?? true {
                later = index
            }
        }
        guard let earlier, let later, hours[later] - hours[earlier] <= 3600 else {
            guard let closest = [earlier, later].compactMap({ $0 }).min(by: { abs(hours[$0] - target) < abs(hours[$1] - target) }),
                  abs(hours[closest] - target) <= Double(maxForecastMatchHours) * 3600 else { return nil }
            var weather = forecast.point(at: closest)
            weather.time = time
            return weather
        }
        let before = forecast.point(at: earlier), after = forecast.point(at: later)
        let share = (target - hours[earlier]) / (hours[later] - hours[earlier])
        func between(_ value: (HourlyWeather) -> Double) -> Double {
            value(before) + (value(after) - value(before)) * share
        }
        func between(_ value: (HourlyWeather) -> Int) -> Int {
            Int(between { Double(value($0)) }.rounded())
        }
        return HourlyWeather(
            time: time, windSpeed: between(\.windSpeed), cloudCover: between(\.cloudCover), cloudCoverLow: between(\.cloudCoverLow),
            cloudCoverMid: between(\.cloudCoverMid), cloudCoverHigh: between(\.cloudCoverHigh), humidity: between(\.humidity),
            // Open-Meteo gives these for the hour before each time.
            windGusts: after.windGusts, precipitation: after.precipitation, place: before.place
        )
    }

    static func getScoreForTime(forecast: WeatherForecast, time: Date, profile: WeatherProfile) -> ScoredConditions? {
        if profile == .night && !isDark(at: time, in: forecast) { return nil }
        return weather(at: time, in: forecast).map { scoreWeatherConditions(profile: profile, weather: $0) }
    }

    /// The weather of a few hours in a row: the mean of each value, and the highest gust.
    private static func mean(of hours: [HourlyWeather]) -> HourlyWeather {
        var mean = hours[0]
        guard hours.count > 1 else { return mean }
        func average(_ values: [Double]) -> Double { values.reduce(0, +) / Double(values.count) }
        func average(_ value: (HourlyWeather) -> Int) -> Int { Int(average(hours.map { Double(value($0)) }).rounded()) }
        mean.windSpeed = average(hours.map(\.windSpeed))
        mean.cloudCover = average(\.cloudCover)
        mean.cloudCoverLow = average(\.cloudCoverLow)
        mean.cloudCoverMid = average(\.cloudCoverMid)
        mean.cloudCoverHigh = average(\.cloudCoverHigh)
        mean.humidity = average(\.humidity)
        mean.windGusts = hours.compactMap(\.windGusts).max()
        let rain = hours.compactMap(\.precipitation)
        mean.precipitation = rain.isEmpty ? nil : average(rain)
        return mean
    }

    /// A meteor shower can peak in broad daylight locally. Use only a forecast
    /// hour with the Sun below civil twilight while the shower is active.
    static func nightNearPeak(forecast: WeatherForecast, shower: MeteorShowerEvent, now: Date, zone: TimeZone) -> HourlyWeather? {
        let peak = shower.peakDate
        return darkHour(
            near: peak, from: max(shower.startDate, peak.addingTimeInterval(-12 * 3600)),
            to: min(shower.endDate, peak.addingTimeInterval(12 * 3600)), forecast: forecast, now: now
        )
    }

    /// A comet's nominal peak instant can be daytime locally too: the dark hour nearest it within 12 hours.
    static func nightNearPeak(forecast: WeatherForecast, comet: CometEvent, now: Date, zone: TimeZone) -> HourlyWeather? {
        let peak = comet.peakDate
        return darkHour(
            near: peak, from: peak.addingTimeInterval(-12 * 3600),
            to: peak.addingTimeInterval(12 * 3600), forecast: forecast, now: now
        )
    }

    /// The forecast hour in `[start, end]` nearest `peak`, not before the current hour, with the Sun
    /// at or below −6°.
    private static func darkHour(
        near peak: Date, from start: Date, to end: Date, forecast: WeatherForecast, now: Date
    ) -> HourlyWeather? {
        let earliest = max(WeatherForecast.hourStart(of: now), start)
        guard earliest <= end else { return nil }
        var best: HourlyWeather?
        for index in 0..<forecast.hourly.count {
            let time = Date(timeIntervalSince1970: forecast.hourly.time[index])
            guard time >= earliest, time <= end else { continue }
            if let best, abs(time.timeIntervalSince(peak)) >= abs(best.time.timeIntervalSince(peak)) { continue }
            if isDark(at: time, in: forecast) {
                best = weather(at: time, in: forecast)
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

    /// What to score on local date `day` (ALGORITHM.md → "Daily photo score"), from the real
    /// sun times of that date at the forecast's coordinates in the location time zone.
    /// - Sunrise and sunset: the event itself (none without one). A sunrise is over when the morning golden
    ///   hour ends and a sunset at dusk, each after 60 min at the latest.
    /// - Night: `dusk(D) ≤ h < dawn(D + 1)`. Without dusk: 18:00 if the noon sun is below −6°
    ///   (deep polar night), otherwise none (white night). Without dawn(D + 1): see `SunCalculator.nightEnd`.
    ///   These are search bounds only. Each night hour must also pass `isDark`, and the darkest hours win.
    static func candidateWindows(
        day: Date, latitude: Double, longitude: Double, timeZone: TimeZone
    ) -> (sunrise: (time: Date, end: Date)?, sunset: (time: Date, end: Date)?, night: Range<Date>?) {
        let calendar = AstroDateHelper.calendar(for: timeZone)
        let dayStart = AstroDateHelper.localMidnight(for: day, in: timeZone)
        let nextDay = AstroDateHelper.addDays(1, to: dayStart, in: timeZone)

        let today = SunCalculator.getSunTimes(date: dayStart, lat: latitude, lon: longitude, timeZone: timeZone)
        let tomorrow = SunCalculator.getSunTimes(date: nextDay, lat: latitude, lon: longitude, timeZone: timeZone)

        func window(_ time: Date?, until light: Date?) -> (time: Date, end: Date)? {
            time.map { time in
                let latest = time.addingTimeInterval(60 * 60)
                return (time: time, end: min(light ?? latest, latest))
            }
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
        let nightEnd = SunCalculator.nightEnd(tomorrow, on: nextDay, timeZone: timeZone)

        var nightWindow: Range<Date>?
        if let nightStart, let nightEnd, nightStart < nightEnd {
            nightWindow = nightStart..<nightEnd
        }
        return (window(today.sunrise, until: today.goldenHourMorningEnd), window(today.sunset, until: today.dusk), nightWindow)
    }

    /// Keep a winner per profile and the overall winner for the dashboard. The location's
    /// resolved zone takes precedence over a zone inferred from the forecast grid.
    static func buildDailyPhotoScores(
        _ forecast: WeatherForecast, now: Date = Date(), timeZone resolvedZone: TimeZone? = nil
    ) -> [DailyPhotoScore] {
        let timeZone = resolvedZone ?? forecast.timeZone
        let calendar = AstroDateHelper.calendar(for: timeZone)
        let points = forecast.points.filter { $0.time >= WeatherForecast.hourStart(of: now) }.sorted { $0.time < $1.time }
        guard let first = points.first, let last = points.last else { return [] }
        let forecastEnd = last.time.addingTimeInterval(3600)

        func sunWindow(_ event: (time: Date, end: Date)?, _ profile: WeatherProfile) -> PhotoWindow? {
            guard let event, now < event.end,
                  let conditions = getScoreForTime(forecast: forecast, time: event.time, profile: profile) else { return nil }
            return PhotoWindow(bestTime: event.time, end: event.end, conditions: conditions)
        }

        /// The best hours in a row of what is left of a night: up to three, with as many of the darkest as there are.
        func nightWindow(_ range: Range<Date>) -> PhotoWindow? {
            guard now < range.upperBound else { return nil }
            let candidates = points.filter { range.contains($0.time) }.compactMap { point -> (weather: HourlyWeather, sun: Double, moonlight: Double)? in
                let sun = SunCalculator.getSunPosition(date: point.time, lat: forecast.latitude, lon: forecast.longitude).altitude
                guard sun <= -6, let weather = weather(at: point.time, in: forecast) else { return nil }
                // A rising Moon can go from none of its light to all of it within the hour.
                let end = min(point.time.addingTimeInterval(3600), range.upperBound)
                return (weather, sun, (moonlight(at: point.time, place: point.place) + moonlight(at: end, place: point.place)) / 2)
            }
            guard let limit = [-18.0, -12, -6].first(where: { limit in candidates.contains { $0.sun <= limit } }) else { return nil }
            var best: (rank: (dark: Int, length: Int, score: Int), window: PhotoWindow)?
            for start in candidates.indices {
                var end = start + 1
                while end < min(start + nightHours, candidates.count),
                      candidates[end].weather.time.timeIntervalSince(candidates[end - 1].weather.time) == 3600 { end += 1 }
                let hours = candidates[start..<end]
                let conditions = scoreWeatherConditions(
                    profile: .night, weather: mean(of: hours.map(\.weather)), moonlight: hours.reduce(0) { $0 + $1.moonlight } / Double(hours.count)
                )
                let rank = (hours.count { $0.sun <= limit }, hours.count, conditions.score)
                if let best, best.rank >= rank { continue }
                best = (rank, PhotoWindow(
                    bestTime: hours[start].weather.time, end: min(hours[end - 1].weather.time.addingTimeInterval(3600), range.upperBound),
                    conditions: conditions
                ))
            }
            return best?.window
        }

        // Include the previous evening for the remaining hours of an overnight shoot.
        let firstDate = calendar.startOfDay(for: first.time)
        let previous = AstroDateHelper.addDays(-1, to: firstDate, in: timeZone)
        var dates = [calendar.startOfDay(for: previous)]
        for point in points {
            let start = calendar.startOfDay(for: point.time)
            if dates.last != start { dates.append(start) }
        }

        // One day more than the list shows, for the trend of its last row.
        var days: [ScoredDay] = []
        for date in dates {
            guard days.count <= maxDays else { break }
            let ranges = candidateWindows(
                day: date, latitude: forecast.latitude, longitude: forecast.longitude, timeZone: timeZone
            )
            let windows = [
                sunWindow(ranges.sunrise, .sunrise), sunWindow(ranges.sunset, .sunset), ranges.night.flatMap(nightWindow)
            ].compactMap { $0 }
            guard !windows.isEmpty else { continue }
            days.append(ScoredDay(date: date, windows: windows, hasWholeNight: ranges.night.map { $0.upperBound <= forecastEnd } ?? false))
        }

        return days.prefix(maxDays).enumerated().compactMap { index, day in
            let next = days.dropFirst(index + 1).first.flatMap {
                AstroDateHelper.dayDifference(from: day.date, to: $0.date, in: timeZone) == 1 ? $0 : nil
            }
            let windows = day.windows.map { window in
                var window = window
                if window.profile != .night || next?.hasWholeNight == true,
                   let later = next?.windows.first(where: { $0.profile == window.profile }) {
                    window.trendDelta = later.score - window.score
                }
                return window
            }
            // Tie break: the earlier time, then their order in the day for an exact tie.
            guard let best = windows.min(by: { ($1.score, $0.bestTime) < ($0.score, $1.bestTime) }) else { return nil }
            return DailyPhotoScore(
                date: Formatting.string(from: day.date, pattern: "yyyy-MM-dd", timeZone: timeZone),
                displayDate: day.date, windows: windows, best: best
            )
        }
    }

    /// The sunrise, the sunset and the best remaining night hour of one local date, and whether the
    /// forecast reaches the end of that night: the best of half a night says nothing about a trend.
    private struct ScoredDay {
        let date: Date
        let windows: [PhotoWindow]
        let hasWholeNight: Bool
    }

    static func isGoodWeather(_ score: Int) -> Bool {
        score >= goodWeatherScore
    }
}
