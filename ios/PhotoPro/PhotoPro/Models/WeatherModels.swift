import Foundation

/// A forecast can supersede a provisional zone, but never a zone verified at the pin.
extension TimeZone {
    static func forPlace(verified: String?, forecast: WeatherForecast?, fallback: String?) -> TimeZone? {
        verified.flatMap(TimeZone.init(identifier:))
            ?? forecast.flatMap { TimeZone(identifier: $0.timezone) }
            ?? fallback.flatMap(TimeZone.init(identifier:))
    }
}

struct WeatherForecast: Codable, Sendable {
    /// The **requested** coordinates (Open-Meteo snaps its response to a grid, so those never match).
    var latitude: Double
    var longitude: Double
    /// IANA time zone reported by Open-Meteo. Empty when unavailable.
    var timezone: String
    var hourly: HourlyForecast
    var fetchedAt: TimeInterval

    struct HourlyForecast: Codable, Sendable {
        /// Absolute instants (unix seconds), whole hours in UTC.
        var time: [TimeInterval]
        var windSpeed10m: [Double]
        var cloudCover: [Int]
        var cloudCoverLow: [Int]
        var cloudCoverMid: [Int]
        var cloudCoverHigh: [Int]
        var relativeHumidity2m: [Int]
        /// Highest gust and total rain or snow (mm) of the hour before each time. `nil` in forecasts
        /// saved before these were requested.
        var windGusts10m: [Double?]? = nil
        var precipitation: [Double?]? = nil

        var count: Int {
            [time.count, windSpeed10m.count, cloudCover.count, cloudCoverLow.count,
             cloudCoverMid.count, cloudCoverHigh.count, relativeHumidity2m.count].min() ?? 0
        }
    }

    var cacheKey: String { LocationKey.make(latitude: latitude, longitude: longitude) }

    /// A forecast this old is loaded again.
    static let refreshAge: TimeInterval = 3 * 3600
    /// Alerts and widgets say nothing about the weather from an older forecast than this. The app
    /// itself still shows one, with its age.
    static let trustedAge: TimeInterval = 24 * 3600

    /// Whether the forecast was at most `age` old at `date`. One from the future is not trusted.
    func isWithin(_ age: TimeInterval, at date: Date) -> Bool {
        (0...age).contains(date.timeIntervalSince1970 - fetchedAt)
    }

    /// The start of the forecast hour that contains `date`. In a zone such as India's it is at half past.
    static func hourStart(of date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 3600).rounded(.down) * 3600)
    }

    /// Location time zone, falling back to the device's.
    var timeZone: TimeZone { TimeZone(identifier: timezone) ?? .current }

    func point(at index: Int) -> HourlyWeather {
        HourlyWeather(
            time: Date(timeIntervalSince1970: hourly.time[index]),
            windSpeed: hourly.windSpeed10m[index],
            cloudCover: hourly.cloudCover[index],
            cloudCoverLow: hourly.cloudCoverLow[index],
            cloudCoverMid: hourly.cloudCoverMid[index],
            cloudCoverHigh: hourly.cloudCoverHigh[index],
            humidity: hourly.relativeHumidity2m[index],
            windGusts: Self.value(at: index, in: hourly.windGusts10m),
            precipitation: Self.value(at: index, in: hourly.precipitation),
            place: .init(latitude: latitude, longitude: longitude)
        )
    }

    var points: [HourlyWeather] { (0..<hourly.count).map(point(at:)) }

    private static func value(at index: Int, in values: [Double?]?) -> Double? {
        guard let values, values.indices.contains(index) else { return nil }
        return values[index]
    }
}

struct HourlyWeather: Sendable {
    var time: Date
    var windSpeed: Double
    var cloudCover: Int
    var cloudCoverLow: Int
    var cloudCoverMid: Int
    var cloudCoverHigh: Int
    var humidity: Int
    /// `nil` when unknown, which leaves a score unchanged.
    var windGusts: Double? = nil
    var precipitation: Double? = nil
    /// Where the forecast is for. Without it the Moon counts as up.
    var place: Place? = nil

    struct Place: Sendable {
        var latitude: Double
        var longitude: Double
    }
}

enum WeatherProfile: String, CaseIterable, Sendable {
    case sunrise
    case sunset
    case night
    /// Eclipses, full moons and Moon alignments: any cloud hurts and the Moon's brightness does not count.
    case clearSky = "clear-sky"

    var label: String {
        switch self {
        case .sunrise: return "Sunrise"
        case .sunset: return "Sunset"
        case .night: return "Night"
        case .clearSky: return "Clear sky"
        }
    }

    var symbol: String {
        switch self {
        case .sunrise: return "sunrise.fill"
        case .sunset: return "sunset.fill"
        case .night: return "moon.stars.fill"
        case .clearSky: return "eye.fill"
        }
    }

    /// Scored at the instant of the rise or set, for its color.
    var isSunEvent: Bool { self == .sunrise || self == .sunset }
}

struct ScoredConditions: Sendable {
    var profile: WeatherProfile
    var score: Int
    var windScore: Int
    var cloudScore: Int
    var humidityScore: Int
    var moonScore: Int
    var rating: String
    var summary: String
    /// Sub-scores in display order (e.g. "Low/mid clear", "High clouds", "Wind").
    var breakdown: [ScoreComponent]
    // Raw weather values for display
    var windSpeed: Double
    var windGusts: Double?
    var cloudCover: Int
    var humidity: Int
    var precipitation: Double?
    var customRule: ScoreRule? = nil
}

struct ScoreComponent: Hashable, Sendable {
    var label: String
    var value: Int
    var weight: Int? = nil
}

/// The sunrise, the sunset, or the best hours in a row that remain of a night.
struct PhotoWindow: Identifiable, Sendable {
    var id: WeatherProfile { profile }
    /// The rise or set itself, or the start of the best hours of a night.
    let bestTime: Date
    /// When there is nothing left of it to shoot, or of its best hours for a night.
    var end = Date.distantFuture
    let conditions: ScoredConditions
    /// The next day's best score for the same profile minus this one. `nil` when that day has none,
    /// or when the forecast ends before its window does.
    var trendDelta: Int?
    var profile: WeatherProfile { conditions.profile }
    var score: Int { conditions.score }
    var trend: ScoreTrend? {
        guard let trendDelta else { return nil }
        if trendDelta >= 10 { return .improving }
        if trendDelta <= -10 { return .declining }
        return .steady
    }
}

struct DailyPhotoScore: Identifiable, Sendable {
    var id: String { date }
    /// Local date of the sunrise, the sunset and the start of the night. The best hours of that night may
    /// be on the following date.
    let date: String
    let displayDate: Date
    /// What is left of the sunrise, the sunset and the night, in that order.
    let windows: [PhotoWindow]
    let best: PhotoWindow

    var bestTime: Date { best.bestTime }
    var bestProfile: WeatherProfile { best.profile }
    var score: Int { best.score }
    var conditions: ScoredConditions { best.conditions }
    var trend: ScoreTrend? { best.trend }
    var trendDelta: Int? { best.trendDelta }
}

enum ScoreTrend: String, Sendable {
    case improving
    case steady
    case declining

    var label: String {
        switch self {
        case .improving: return "↗ improving"
        case .steady: return "→ steady"
        case .declining: return "↘ getting worse"
        }
    }

    /// The label without its arrow, for VoiceOver.
    var spokenLabel: String {
        switch self {
        case .improving: return "Improving"
        case .steady: return "Steady"
        case .declining: return "Getting worse"
        }
    }
}
