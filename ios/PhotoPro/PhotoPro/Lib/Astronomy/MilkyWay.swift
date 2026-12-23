import Foundation

/// When the core of the Milky Way can be photographed from a place (ALGORITHM.md → "Milky Way Core"):
/// high enough, clear of the real skyline, in a dark sky and without moonlight.
enum MilkyWay {
    /// Below this apparent altitude the air dims the core too much, in degrees.
    static let minimumAltitude = 5.0
    /// Moonlight up to this counts as none: a thin crescent, or a Moon about to rise. It is the
    /// illumination in percent times the share that `WeatherScoring.moonlightShare` gives.
    static let maximumMoonlight = 20.0
    static let shortestWindow: TimeInterval = 30 * 60
    private static let step: TimeInterval = 5 * 60

    struct Position: Equatable, Sendable {
        /// Refracted, in degrees.
        var altitude: Double
        /// Degrees from north, clockwise.
        var azimuth: Double
    }

    /// Why the core cannot be photographed at an instant, or that it can. The first that applies.
    enum Condition: Sendable {
        case low, bright, hidden, moonlit, clear
    }

    struct Sample: Sendable {
        let time: Date
        let position: Position
        let condition: Condition
    }

    struct Window: Equatable, Sendable {
        let start: Date
        let end: Date
        /// When the core stands highest inside the window.
        let best: Date
        let position: Position
        /// What holds just before the start and just after the end. `clear` when nothing ends it.
        let before: Condition
        let after: Condition
        let isMoonless: Bool

        var duration: TimeInterval { end.timeIntervalSince(start) }
        func contains(_ time: Date) -> Bool { time >= start && time <= end }
    }

    enum Obstacle: Sendable {
        /// The core never gets high enough at this latitude.
        case latitude
        /// The Sun never gets 12° down that night.
        case noDarkness
        case skyline
        /// The core is high enough only while the Sun is up or not far below the horizon.
        case season
    }

    struct Night: Sendable {
        /// Local noon of the date on which the night starts.
        let evening: Date
        let window: Window?
        /// Why there is no window.
        let obstacle: Obstacle?
        /// The Sun does not stay 18° down for an hour, so the window is in nautical twilight.
        let isTwilight: Bool
        /// The core's whole pass above the horizon around the window, or around where the skyline hides it.
        let path: [Sample]
    }

    /// Consecutive nights that each have a window without moonlight.
    struct Period: Sendable {
        let first: Date
        let last: Date
        /// The night with the longest window.
        let best: Night
    }

    // MARK: - Position

    /// Sagittarius A*, the centre of the galaxy, at J2000.0.
    private static let j2000 = (rightAscension: 266.4168371, declination: -29.0078106)

    /// Right ascension and declination in degrees at the mean equinox of `date` (Meeus 21.2 to 21.4).
    static func coreEquatorial(at date: Date) -> (rightAscension: Double, declination: Double) {
        precess(j2000.rightAscension, j2000.declination, to: date)
    }

    static func precess(_ rightAscension: Double, _ declination: Double, to date: Date) -> (rightAscension: Double, declination: Double) {
        let rad = Double.pi / 180
        let t = (SolarLongitude.getJulianDate(date) - 2451545.0) / 36525
        let zeta = (2306.2181 * t + 0.30188 * t * t + 0.017998 * t * t * t) / 3600 * rad
        let z = (2306.2181 * t + 1.09468 * t * t + 0.018203 * t * t * t) / 3600 * rad
        let theta = (2004.3109 * t - 0.42665 * t * t - 0.041833 * t * t * t) / 3600 * rad
        let start = rightAscension * rad + zeta, dec = declination * rad
        let a = cos(dec) * sin(start)
        let b = cos(theta) * cos(dec) * cos(start) - sin(theta) * sin(dec)
        let c = sin(theta) * cos(dec) * cos(start) + cos(theta) * sin(dec)
        return (normalized((atan2(a, b) + z) / rad), asin(c) / rad)
    }

    /// Greenwich mean sidereal time in degrees (Meeus 12.4).
    static func siderealTime(at date: Date) -> Double {
        let days = SolarLongitude.getJulianDate(date) - 2451545.0
        let t = days / 36525
        return normalized(280.46061837 + 360.98564736629 * days + 0.000387933 * t * t - t * t * t / 38_710_000)
    }

    private static func normalized(_ degrees: Double) -> Double {
        let value = degrees.truncatingRemainder(dividingBy: 360)
        return value < 0 ? value + 360 : value
    }

    static func corePosition(at date: Date, latitude: Double, longitude: Double) -> Position {
        Sky(evening: date, latitude: latitude, longitude: longitude, profile: nil, sunLimit: -18).position(at: date)
    }

    // MARK: - One night

    /// Everything that stays the same during a night.
    private struct Sky {
        let latitude: Double
        let longitude: Double
        /// Without one the horizon is level.
        let profile: HorizonProfile?
        let sunLimit: Double
        private let core: (rightAscension: Double, declination: Double)

        init(evening: Date, latitude: Double, longitude: Double, profile: HorizonProfile?, sunLimit: Double) {
            self.latitude = latitude
            self.longitude = longitude
            self.profile = profile
            self.sunLimit = sunLimit
            core = coreEquatorial(at: evening)
        }

        /// Degrees west of the meridian, −180 to 180.
        func hourAngle(at date: Date) -> Double {
            remainder(siderealTime(at: date) + longitude - core.rightAscension, 360)
        }

        func position(at date: Date) -> Position {
            let rad = Double.pi / 180
            let hour = hourAngle(at: date) * rad, lat = latitude * rad, dec = core.declination * rad
            let altitude = asin(sin(lat) * sin(dec) + cos(lat) * cos(dec) * cos(hour)) / rad
            let azimuth = atan2(sin(hour), cos(hour) * sin(lat) - tan(dec) * cos(lat)) / rad + 180
            // Meeus 16.4. Below the horizon it only has to keep the altitude below 0.
            let refraction = altitude > -1 ? 1.02 / tan((altitude + 10.3 / (altitude + 5.11)) * rad) / 60 : 0
            return Position(altitude: altitude + refraction, azimuth: normalized(azimuth))
        }

        func condition(at date: Date) -> Condition { condition(at: date, position: position(at: date)) }

        func condition(at date: Date, position: Position) -> Condition {
            if position.altitude < minimumAltitude { return .low }
            if SunCalculator.getSunPosition(date: date, lat: latitude, lon: longitude).altitude > sunLimit { return .bright }
            if let profile, position.altitude <= profile.skyline(atAzimuth: position.azimuth) + TerrainHorizon.levelDip { return .hidden }
            let place = HourlyWeather.Place(latitude: latitude, longitude: longitude)
            let share = WeatherScoring.moonlightShare(at: date, place: place)
            return share * MoonCalculator.illuminationPercent(at: date) > maximumMoonlight ? .moonlit : .clear
        }
    }

    /// Hours the Sun spends below `altitude` in the night around `midnight`.
    static func darkHours(below altitude: Double, latitude: Double, midnight: Date) -> Double {
        let rad = Double.pi / 180
        let declination = SolarLongitude.getSunEquatorial(midnight).declination * rad
        let cosine = (sin(altitude * rad) - sin(latitude * rad) * sin(declination)) / (cos(latitude * rad) * cos(declination))
        return 24 - acos(min(1, max(-1, cosine))) / rad * 2 / 15
    }

    /// The night that starts on the local date of `day`.
    static func night(
        of day: Date, latitude: Double, longitude: Double, timeZone: TimeZone, profile: HorizonProfile?
    ) -> Night {
        let evening = AstroDateHelper.localNoon(for: day, in: timeZone)
        let end = AstroDateHelper.localNoon(for: AstroDateHelper.addDays(1, to: evening, in: timeZone), in: timeZone)
        func none(_ obstacle: Obstacle, twilight: Bool = false, path: [Sample] = []) -> Night {
            Night(evening: evening, window: nil, obstacle: obstacle, isTwilight: twilight, path: path)
        }

        guard 90 - abs(latitude - coreEquatorial(at: evening).declination) >= minimumAltitude else { return none(.latitude) }
        let midnight = evening.addingTimeInterval(end.timeIntervalSince(evening) / 2)
        let isTwilight = darkHours(below: -18, latitude: latitude, midnight: midnight) < 1
        guard !isTwilight || darkHours(below: -12, latitude: latitude, midnight: midnight) > 0 else { return none(.noDarkness) }

        let sky = Sky(evening: evening, latitude: latitude, longitude: longitude, profile: profile, sunLimit: isTwilight ? -12 : -18)
        var samples: [Sample] = []
        var time = evening
        while time <= end {
            let position = sky.position(at: time)
            samples.append(Sample(time: time, position: position, condition: sky.condition(at: time, position: position)))
            time = time.addingTimeInterval(step)
        }

        let window = longestWindow(in: samples, sky: sky, allowing: [.clear])
            ?? longestWindow(in: samples, sky: sky, allowing: [.clear, .moonlit])
        if let window {
            return Night(evening: evening, window: window, obstacle: nil, isTwilight: isTwilight, path: pass(around: window.best, in: samples))
        }
        let hidden = samples.filter { $0.condition == .hidden }.max { $0.position.altitude < $1.position.altitude }
        guard let hidden else { return none(.season, twilight: isTwilight) }
        return none(.skyline, twilight: isTwilight, path: pass(around: hidden.time, in: samples))
    }

    /// The longest run of `allowed` conditions, its ends bisected to within 10 seconds, if it is long enough.
    private static func longestWindow(in samples: [Sample], sky: Sky, allowing allowed: Set<Condition>) -> Window? {
        /// The change between two instants, and the condition on the side outside the window.
        func edge(inside: Date, outside: Date?) -> (time: Date, condition: Condition) {
            guard var outside else { return (inside, .clear) }
            var inside = inside
            while abs(outside.timeIntervalSince(inside)) > 10 {
                let middle = inside.addingTimeInterval(outside.timeIntervalSince(inside) / 2)
                if allowed.contains(sky.condition(at: middle)) { inside = middle } else { outside = middle }
            }
            return (inside, sky.condition(at: outside))
        }

        var longest: Window?
        for run in samples.indices.split(whereSeparator: { !allowed.contains(samples[$0].condition) }) {
            guard let first = run.first, let last = run.last else { continue }
            // Near the South Pole in winter a run can last from noon to noon.
            let start = edge(inside: samples[first].time, outside: first > samples.startIndex ? samples[first - 1].time : nil)
            let end = edge(inside: samples[last].time, outside: last + 1 < samples.endIndex ? samples[last + 1].time : nil)
            guard end.time.timeIntervalSince(start.time) >= max(shortestWindow, longest?.duration ?? 0) else { continue }
            // The core is highest on the meridian, which it reaches once a sidereal day, or at one of the ends.
            let toMeridian = (360 - sky.hourAngle(at: start.time)).truncatingRemainder(dividingBy: 360) / 360.98564736629 * 86_400
            let transit = start.time.addingTimeInterval(toMeridian)
            let ends = [start.time, end.time].max { sky.position(at: $0).altitude < sky.position(at: $1).altitude }!
            let best = transit <= end.time ? transit : ends
            longest = Window(
                start: start.time, end: end.time, best: best, position: sky.position(at: best),
                before: start.condition, after: end.condition, isMoonless: !allowed.contains(.moonlit)
            )
        }
        return longest
    }

    /// The unbroken stretch above the horizon that contains `time`.
    private static func pass(around time: Date, in samples: [Sample]) -> [Sample] {
        samples.split { $0.position.altitude <= 0 }
            .first { $0.first!.time <= time.addingTimeInterval(step) && $0.last!.time >= time.addingTimeInterval(-step) }
            .map(Array.init) ?? []
    }

    // MARK: - The nights ahead

    /// The next `count` periods within a year from the local date of `day`.
    static func periods(
        from day: Date, count: Int, latitude: Double, longitude: Double, timeZone: TimeZone, profile: HorizonProfile?
    ) -> [Period] {
        guard 90 - abs(latitude - coreEquatorial(at: day).declination) >= minimumAltitude else { return [] }
        var periods: [Period] = []
        var run: [Night] = []
        func close() {
            guard let first = run.first, let last = run.last else { return }
            let best = run.dropFirst().reduce(first) { ($1.window?.duration ?? 0) > ($0.window?.duration ?? 0) ? $1 : $0 }
            periods.append(Period(first: first.evening, last: last.evening, best: best))
            run = []
        }
        let start = AstroDateHelper.localNoon(for: day, in: timeZone)
        for offset in 0..<366 {
            if Task.isCancelled || periods.count == count { return periods }
            let night = night(
                of: AstroDateHelper.addDays(offset, to: start, in: timeZone), latitude: latitude, longitude: longitude,
                timeZone: timeZone, profile: profile
            )
            if night.window?.isMoonless == true { run.append(night) } else { close() }
        }
        close()
        return Array(periods.prefix(count))
    }
}
