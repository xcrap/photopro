import Foundation

/// The night that starts on a local day (ALGORITHM.md → "Tonight"): from its sunset to the next
/// sunrise, or from noon to noon while the Sun stays below the horizon.
struct NightSky: Sendable {
    struct Key: Equatable, Sendable {
        /// Local noon of the date on which the night starts.
        let evening: Date
        let latitude: Double
        let longitude: Double
        let timeZone: TimeZone
    }

    let evening: Date
    let sunset: Date?
    let sunrise: Date?
    /// When the Sun gets 18° down, and when it leaves there again.
    let darkStart: Date?
    let darkEnd: Date?
    let sky: DaySky
    /// Every moonrise and moonset of the night.
    let moonCrossings: [MoonCrossing]

    /// Nil when the Sun does not set.
    init?(_ key: Key) {
        func sun(_ day: Date) -> SunTimes {
            SunCalculator.getSunTimes(date: day, lat: key.latitude, lon: key.longitude, timeZone: key.timeZone)
        }
        let nextNoon = AstroDateHelper.addDays(1, to: key.evening, in: key.timeZone)
        let today = sun(key.evening), tomorrow = sun(nextNoon)
        guard let start = today.sunset ?? (today.polarState == .alwaysDown ? key.evening : nil),
              let end = tomorrow.sunrise ?? (tomorrow.polarState == .alwaysDown ? nextNoon : nil), end > start else { return nil }
        evening = key.evening
        sunset = today.sunset
        sunrise = tomorrow.sunrise
        darkStart = today.nightStart
        darkEnd = tomorrow.nightEnd
        sky = DaySky(DaySky.Key(start: start, end: end, latitude: key.latitude, longitude: key.longitude))
        moonCrossings = [key.evening, nextNoon].flatMap { day in
            MoonCalculator.getUpcomingCrossings(from: day, live: false, lat: key.latitude, lon: key.longitude, timeZone: key.timeZone)
        }
        .filter { $0.time > start && $0.time < end }
    }

    /// Local noon of the evening that counts at `now`: yesterday's until its night is over for stars, as
    /// for the scores on Home and in Week.
    static func evening(at now: Date, latitude: Double, longitude: Double, timeZone: TimeZone) -> Date {
        let noon = AstroDateHelper.localNoon(for: now, in: timeZone)
        let today = SunCalculator.getSunTimes(date: noon, lat: latitude, lon: longitude, timeZone: timeZone)
        guard let end = SunCalculator.nightEnd(today, on: noon, timeZone: timeZone), now < end else { return noon }
        return AstroDateHelper.addDays(-1, to: noon, in: timeZone)
    }

    /// "5h 12m fully dark without the Moon", or why there is none.
    var darkSummary: String {
        guard dark >= Self.shortestDark else { return "The sky does not get fully dark" }
        let free = sky.darkWithoutMoon
        guard free >= Self.shortestDark else { return "The Moon is up through the dark hours" }
        return "\(Formatting.formatDuration(minutes: free / 60)) fully dark without the Moon"
    }

    /// Twilight is outside the score. A custom rule may also ignore clouds or moonlight entirely.
    func title(for conditions: ScoredConditions) -> String {
        let custom = conditions.customRule != nil
        if conditions.score >= 50 && dark < Self.shortestDark {
            return custom ? "\(conditions.rating) score, bright sky" : "\(conditions.rating) weather, bright sky"
        }
        return custom ? "\(conditions.rating) night score" : "\(conditions.rating) night for stars"
    }

    /// The time with the Sun at least 18° down.
    private var dark: TimeInterval {
        sky.bands.filter { $0.light == .night }.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) }
    }

    /// Why a night with a forecast has no score. Scores need a whole hour with the Sun 6° down that is
    /// still ahead. They stop at 6:00 in a polar night, and cover seven nights.
    func unscored(at now: Date) -> String {
        let dark = sky.bands.filter { $0.light == .twilight || $0.light == .night }
        guard let dusk = dark.first?.start, let dawn = dark.last?.end,
              (dusk.timeIntervalSince1970 / 3600).rounded(.up) * 3600 < dawn.timeIntervalSince1970 else { return "Too bright for a night score" }
        if now >= sky.end { return "This night is over" }
        if dawn.timeIntervalSince(now) < 3600 { return "This night is almost over" }
        return now >= sky.start ? "The scored hours of this night are over" : "Too far ahead for a night score"
    }

    /// Less dark time than this counts as none, and so does less without the Moon.
    static let shortestDark: TimeInterval = 15 * 60

    /// "Until 2:13 AM", "From 10:04 PM", "Up all night" and so on. A polar night of 24 hours can hold
    /// three crossings: "Until 12:40, then 16:11 to 11:43".
    func moonSummary(format: TimeFormat, timeZone: TimeZone) -> String {
        guard !moonCrossings.isEmpty else { return sky.moonUp.isEmpty ? "Down all night" : "Up all night" }
        var spells: [String] = []
        var rise: String?
        for crossing in moonCrossings {
            let time = Formatting.formatTime(crossing.time, format: format, timeZone: timeZone)
            if crossing.isRise {
                rise = time
            } else {
                spells.append(rise.map { "\($0) to \(time)" } ?? "until \(time)")
                rise = nil
            }
        }
        if let rise { spells.append("from \(rise)") }
        let text = spells.joined(separator: ", then ")
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    struct DarkHours: Identifiable, Sendable {
        let evening: Date
        let hours: Double
        var id: Date { evening }
    }

    /// The dark time without the Moon of this night and the ones after it.
    static func darkHours(_ key: Key, nights: Int) -> [DarkHours] {
        (0..<nights).map { offset in
            let evening = AstroDateHelper.addDays(offset, to: key.evening, in: key.timeZone)
            let night = NightSky(Key(evening: evening, latitude: key.latitude, longitude: key.longitude, timeZone: key.timeZone))
            return DarkHours(evening: evening, hours: (night?.sky.darkWithoutMoon ?? 0) / 3600)
        }
    }
}
