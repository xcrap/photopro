import Foundation

enum NextEventType {
    case fullMoon(FullMoonEvent)
    case proximity(ProximityEvent)
    case meteorShower(MeteorShowerEvent)
    case comet(CometEvent)
    case solarEclipse(EclipseEvent)
    case lunarEclipse(EclipseEvent)
}

struct NextEvent: Identifiable {
    var id: String { "\(type)-\(date.timeIntervalSince1970)" }
    var date: Date
    var title: String
    var type: String
    var icon: String // SF Symbol name
    var eventType: NextEventType
    /// The evening to go out, for an event of a night. The instant of a peak or a full moon can fall on
    /// the date after it, or in broad daylight.
    var evening: Date?

    /// The day in Home's sky calendar. Live mode names the days around today; on a picked day
    /// "Today" would be the wrong day, so it keeps the date. A comet stays listed after its peak.
    /// - Parameter tonight: the evening of the night that counts as tonight at `reference`.
    func dayLabel(from reference: Date, tonight: Date, live: Bool, timeZone: TimeZone) -> String {
        if let evening {
            switch live ? AstroDateHelper.dayDifference(from: tonight, to: evening, in: timeZone) : .max {
            case -1: return "Last night"
            case 0: return "Tonight"
            case 1: return "Tomorrow night"
            default: return Formatting.formatWeekdayDate(evening, timeZone: timeZone)
            }
        }
        let days = AstroDateHelper.dayDifference(from: reference, to: date, in: timeZone)
        let weekday = Formatting.formatWeekdayDate(date, timeZone: timeZone)
        if case .comet = eventType, days < 0 { return "Peaked \(weekday)" }
        guard live, abs(days) <= 1 else { return weekday }
        return Formatting.formatRelativeDay(date, from: reference, timeZone: timeZone)
    }
}
