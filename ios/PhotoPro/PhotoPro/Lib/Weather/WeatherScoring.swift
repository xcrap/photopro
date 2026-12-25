import Foundation
import SunCalc

private let goodWeatherScore = 70
private let maxForecastMatchHours = 2
private let maxDays = 7

/// Gusts usually reach about twice the mean wind over land. They count once they pass this multiple.
private let gustRatio = 2.5

/// Rain warnings in the standard preset, in mm per hour.
private let rainWarning = 1.0
private let lightRain = 0.2

private func clamp(_ value: Double, min: Double = 0, max: Double = 100) -> Double {
    Swift.max(min, Swift.min(max, value))
}

enum WeatherScoring {
    // MARK: - Individual Scoring Functions

    /// Round decimal half points upward even when binary arithmetic put them just below the tie.
    /// A 1 km/h wind range can amplify the rounding error in a six hour mean by a factor of 100.
    private static func roundedPoints(_ points: Double) -> Int {
        Int((points + 1e-11).rounded())
    }

    static func scoreWind(_ speedKmh: Double, ideal: Double, max: Double) -> Int {
        if speedKmh <= ideal { return 100 }
        if speedKmh >= max { return 0 }
        return roundedPoints(100 - ((speedKmh - ideal) / (max - ideal)) * 100)
    }

    static func scoreHighClouds(_ cloudCoverHigh: Int, ideal: Int = 55) -> Int {
        let idealCenter = Double(ideal)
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

    /// The share left after precipitation. Missing rain data leaves the score unchanged.
    static func rainFactor(_ precipitation: Double?, penalty: Int = 32) -> Double {
        1 - Double(penalty) / 100 * clamp(precipitation ?? 0, max: 2.5)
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

    // MARK: - Profile scoring

    /// A weighted sum alone can let calm air outvote a blocked or moonlit sky.
    private static func skyLimit(_ rule: ScoreRule, clear: Int, layers: Int?, moon: Int?) -> Double {
        if let moon {
            let clouds = rule.limitClouds ? min(100, 20 + 0.9 * Double(clear)) : 100
            return clouds * (rule.limitMoon ? 0.5 + 0.005 * Double(moon) : 1)
        }
        if let layers, rule.limitClouds {
            return 100 - 0.7 * Double(100 - Swift.min(clear, layers))
        }
        return 100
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
        // Keep the standard losses in tenths of a point so exact ties and cutoffs stay exact.
        let blocked = 6 * (100 - blockingCloudScore)
        let colorless = 3 * (100 - highCloudScore)
        let windy = 100 - windScore
        let lostTenths = blocked + colorless + windy
        if windScore < 50 && windy > max(blocked, colorless) { return "Wind may shake a long lens" }
        if (highCloudScore >= 75 && blockingCloudScore >= 70 && lostTenths <= 300) || lostTenths <= 150 {
            return windScore >= 70 ? "Light wind and high clouds favor \(event) color" : "High clouds favor \(event) color"
        }
        if highCloud <= 15 && blockingCloudScore >= 85 { return "Clear sky with little \(event) color" }
        if blocked >= colorless { return "Lower clouds may hide some \(event) color" }
        return highCloud < 55 ? "Few high clouds to catch \(event) color" : "Dense high clouds may mute \(event) color"
    }

    static func summarizeNight(clearSkyScore: Int, windScore: Int, humidityScore: Int, moonScore: Int = 100, precipitation: Double? = nil) -> String {
        // Averaging up to six hourly amounts can put a value just below the warning threshold.
        let rain = (precipitation ?? 0) + 1e-12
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

    /// Keep the standard descriptions for an unchanged rule. Custom rules describe the biggest
    /// actual loss, so a photographer who sets wind to zero never gets a wind warning.
    private static func customSummary(
        factors: [(ScoreFactor, Int)], rule: ScoreRule, weighted: Double, ceiling: Double, dry: Double, highCloud: Int
    ) -> String {
        var loss = min(ceiling, weighted) * (1 - dry)
        var reason = "Rain or snow reduces the score"
        if weighted - ceiling > loss {
            loss = weighted - ceiling
            reason = "Sky conditions limit the score"
        }
        for (factor, value) in factors {
            let cost = Double(100 - value) * rule.share(factor)
            guard cost > loss else { continue }
            loss = cost
            reason = switch factor {
            case .lowerClouds: "Lower clouds may block the light"
            case .highClouds: "High cloud cover is \(highCloud)% against your target of \(rule.idealHighCloud)%"
            case .clearSky, .layers: "Clouds may hide the view"
            case .wind: "Wind exceeds your preferred speed"
            case .humidity: "Humidity may add haze"
            case .darkness: "Moonlight reduces the contrast of faint stars"
            }
        }
        return loss < 0.5 ? "Conditions match your preferences" : reason
    }

    static func scoreWeatherConditions(
        profile: WeatherProfile, weather: HourlyWeather, moonlight: Double? = nil, rules: ScoringRules = .standard
    ) -> ScoredConditions {
        let rule = rules.effectiveRule(for: profile)
        let wind = scoreWind(effectiveWind(weather), ideal: Double(rule.idealWind), max: Double(rule.maxWind))
        let clear = 100 - weather.cloudCover
        let humidity = profile.isSunEvent ? 0 : scoreHumidity(weather.humidity)
        let rain = weather.precipitation
        let dry = rainFactor(rain, penalty: rule.rainPenalty)
        let factors: [(ScoreFactor, Int)]
        let summary: String
        let cloud: Int
        var moon = 0
        var ceiling = 100.0
        switch profile {
        case .sunrise, .sunset:
            let lower = 100 - max(weather.cloudCoverLow, weather.cloudCoverMid)
            cloud = scoreHighClouds(weather.cloudCoverHigh, ideal: rule.idealHighCloud)
            factors = [(.lowerClouds, lower), (.highClouds, cloud), (.wind, wind)]
            summary = summarizeSunset(profile, windScore: wind, highCloudScore: cloud, blockingCloudScore: lower,
                                      highCloud: weather.cloudCoverHigh, precipitation: rain)
        case .night:
            cloud = clear
            let light = moonlight ?? Self.moonlight(at: weather.time, place: weather.place)
            moon = Int(clamp(100 - light).rounded())
            ceiling = skyLimit(rule, clear: clear, layers: nil, moon: moon)
            factors = [(.wind, wind), (.clearSky, clear), (.humidity, humidity), (.darkness, moon)]
            summary = summarizeNight(clearSkyScore: clear, windScore: wind, humidityScore: humidity, moonScore: moon, precipitation: rain)
        case .clearSky:
            cloud = clear
            let layers = 100 - max(weather.cloudCoverLow, weather.cloudCoverMid, weather.cloudCoverHigh)
            ceiling = skyLimit(rule, clear: clear, layers: layers, moon: nil)
            factors = [(.clearSky, clear), (.layers, layers), (.wind, wind), (.humidity, humidity)]
            summary = summarizeClearSky(clearSkyScore: clear, layersScore: layers, windScore: wind, humidityScore: humidity, precipitation: rain)
        }

        // Scores and weights are whole percentages. Sum their products exactly before dividing.
        let hundredths = factors.reduce(0) { $0 + $1.1 * rule.weights[$1.0, default: 0] }
        let weighted = Double(hundredths) / 100
        let score = roundedPoints(min(weighted, ceiling) * dry)
        let custom = rule != ScoringRules.standard[profile]
        var breakdown = rule.factors.compactMap { factor -> ScoreComponent? in
            guard let (_, value) = factors.first(where: { $0.0 == factor }) else { return nil }
            return ScoreComponent(label: factor.label, value: value, weight: rule.weights[factor])
        }
        if ceiling < 100 { breakdown.append(ScoreComponent(label: "Sky limit", value: roundedPoints(ceiling))) }
        if rain != nil && rule.rainPenalty > 0 {
            breakdown.append(ScoreComponent(label: "Dry weather", value: roundedPoints(dry * 100)))
        }
        return ScoredConditions(
            profile: profile, score: score, windScore: wind, cloudScore: cloud, humidityScore: humidity, moonScore: moon,
            rating: getScoreLabel(score),
            summary: custom ? customSummary(factors: factors, rule: rule, weighted: weighted, ceiling: ceiling, dry: dry,
                                             highCloud: weather.cloudCoverHigh) : summary,
            breakdown: breakdown, windSpeed: weather.windSpeed, windGusts: weather.windGusts, cloudCover: weather.cloudCover,
            humidity: weather.humidity, precipitation: rain, customRule: custom ? rule : nil
        )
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

    static func getScoreForTime(forecast: WeatherForecast, time: Date, profile: WeatherProfile, rules: ScoringRules = .standard) -> ScoredConditions? {
        if profile == .night && !isDark(at: time, in: forecast) { return nil }
        return weather(at: time, in: forecast).map { scoreWeatherConditions(profile: profile, weather: $0, rules: rules) }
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
        _ forecast: WeatherForecast, now: Date = Date(), timeZone resolvedZone: TimeZone? = nil, rules: ScoringRules = .standard
    ) -> [DailyPhotoScore] {
        let timeZone = resolvedZone ?? forecast.timeZone
        let calendar = AstroDateHelper.calendar(for: timeZone)
        let points = forecast.points.filter { $0.time >= WeatherForecast.hourStart(of: now) }.sorted { $0.time < $1.time }
        guard let first = points.first, let last = points.last else { return [] }
        let forecastEnd = last.time.addingTimeInterval(3600)

        func sunWindow(_ event: (time: Date, end: Date)?, _ profile: WeatherProfile) -> PhotoWindow? {
            guard let event, now < event.end,
                  let conditions = getScoreForTime(forecast: forecast, time: event.time, profile: profile, rules: rules) else { return nil }
            return PhotoWindow(bestTime: event.time, end: event.end, conditions: conditions)
        }

        /// The best hours in a row of what is left of a night: up to the chosen length, with as many of the darkest as there are.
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
                while end < min(start + rules.nightHours, candidates.count),
                      candidates[end].weather.time.timeIntervalSince(candidates[end - 1].weather.time) == 3600 { end += 1 }
                let hours = candidates[start..<end]
                let conditions = scoreWeatherConditions(
                    profile: .night, weather: mean(of: hours.map(\.weather)), moonlight: hours.reduce(0) { $0 + $1.moonlight } / Double(hours.count),
                    rules: rules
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
