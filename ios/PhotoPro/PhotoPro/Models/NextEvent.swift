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

    /// The day in Home's sky calendar. Live mode names the days around today; on a picked day
    /// "Today" would be the wrong day, so it keeps the date. A comet stays listed after its peak.
    func dayLabel(from reference: Date, live: Bool, timeZone: TimeZone) -> String {
        let days = AstroDateHelper.dayDifference(from: reference, to: date, in: timeZone)
        let weekday = Formatting.formatWeekdayDate(date, timeZone: timeZone)
        if case .comet = eventType, days < 0 { return "Peaked \(weekday)" }
        guard live, abs(days) <= 1 else { return weekday }
        return Formatting.formatRelativeDay(date, from: reference, timeZone: timeZone)
    }
}
