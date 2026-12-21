import Foundation

/// Polar day/night state for a local day (ALGORITHM.md → "Sun Times").
enum PolarState: Sendable {
    case none
    /// No sunrise or sunset that local day, and the Sun is above −0.833° at solar noon.
    case alwaysUp
    /// No sunrise or sunset that local day, and the Sun is below −0.833° at solar noon.
    case alwaysDown

    var message: String? {
        switch self {
        case .none: return nil
        case .alwaysUp: return "Sun stays up all day"
        case .alwaysDown: return "Sun stays below the horizon"
        }
    }
}

/// How a golden or blue hour runs on one local day (ALGORITHM.md → "Photographer hours").
/// The lower and upper altitudes are −4° and +6° for the golden hour, −6° and −4° for the blue hour.
/// A crossing that does not happen stays `nil` and is never replaced by another time: on the day a
/// spell without one begins or ends, a window can be open at one end, or absent.
enum LightSpan: Sendable {
    /// A morning and an evening window, each between its two crossings.
    case morningAndEvening
    /// The Sun never reaches the upper altitude: one window from the lower altitude
    /// rising to the lower altitude setting.
    case allDay
    /// The Sun never sinks to the lower altitude: the morning window runs until the upper
    /// altitude rising, and the evening window from the upper altitude setting through the night.
    case throughTheNight
    /// The Sun stays between the two altitudes all day and all night.
    case allDayAndNight
    /// The Sun stays above or below both altitudes all day.
    case none
}

/// Sun event times for one local day. An event is `nil` when the Sun never reaches its
/// altitude that day (polar day/night) — never substitute another time.
struct SunTimes: Sendable {
    var sunrise: Date?
    var sunset: Date?
    var solarNoon: Date?
    /// Evening golden hour: +6° → −4°.
    var goldenHourStart: Date?
    var goldenHourEnd: Date?
    /// Morning golden hour: −4° → +6°.
    var goldenHourMorningStart: Date?
    var goldenHourMorningEnd: Date?
    /// Morning blue hour: −6° (civil dawn) → −4°.
    var blueHourMorningStart: Date?
    var blueHourMorningEnd: Date?
    /// Evening blue hour: −4° → −6° (civil dusk).
    var blueHourEveningStart: Date?
    var blueHourEveningEnd: Date?
    var dawn: Date?
    var dusk: Date?
    var nauticalDawn: Date?
    var nauticalDusk: Date?
    var nightStart: Date?
    var nightEnd: Date?
    /// Geometric altitude at solar noon, in degrees.
    var noonAltitude: Double?
    var polarState: PolarState = .none
    var goldenHourSpan: LightSpan = .morningAndEvening
    var blueHourSpan: LightSpan = .morningAndEvening
}

struct SunPosition: Sendable {
    var altitude: Double // degrees
    var azimuth: Double  // degrees, 0-360 from north
}
