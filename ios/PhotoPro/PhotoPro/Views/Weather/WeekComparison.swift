import Foundation

/// The days of the forecast side by side. Each row is a local day, even when the best hour of its
/// night falls after midnight.
struct WeekComparison {
    struct Row: Identifiable {
        let day: DailyPhotoScore
        /// The third day after today and later.
        let isUncertain: Bool
        var id: String { day.id }

        func window(_ profile: WeatherProfile) -> PhotoWindow? {
            day.windows.first { $0.profile == profile }
        }
    }

    static let profiles = [WeatherProfile.sunrise, .sunset, .night]

    let rows: [Row]
    /// The day with the highest score, and the earliest of equals. Its best window is `day.best`.
    let best: Row?
    let selectedID: String?

    init(days: [DailyPhotoScore], selectedDate: Date?, now: Date, zone: TimeZone) {
        rows = days.map { day in
            Row(day: day, isUncertain: AstroDateHelper.dayDifference(from: now, to: day.displayDate, in: zone) >= 3)
        }
        best = rows.max { $0.day.score < $1.day.score }

        if let selectedDate {
            let matchingDay = days.first { AstroDateHelper.isSameDay($0.displayDate, selectedDate, in: zone) }
            let match = matchingDay ?? days.first { day in
                day.windows.contains { AstroDateHelper.isSameDay($0.bestTime, selectedDate, in: zone) }
            }
            selectedID = match?.id
        } else {
            selectedID = nil
        }
    }
}
