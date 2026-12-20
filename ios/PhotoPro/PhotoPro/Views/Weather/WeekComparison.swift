import Foundation

/// Each row is an evening, even when its best night hour falls after midnight.
struct WeekComparison {
    struct Row: Identifiable {
        let day: DailyPhotoScore
        let window: PhotoWindow?
        var id: String { day.id }
    }

    let rows: [Row]
    let best: Row?
    let selectedID: String?

    init(days: [DailyPhotoScore], profile: WeatherProfile, selectedDate: Date?, zone: TimeZone) {
        let rows = days.map { day in
            Row(day: day, window: day.windows.first { $0.profile == profile })
        }
        self.rows = rows
        // Scores can be zero. Keep unavailable hours out of the comparison entirely.
        best = rows.filter { $0.window != nil }.max {
            ($0.window?.score ?? 0) < ($1.window?.score ?? 0)
        }

        if let selectedDate {
            let matchingEvening = days.first { AstroDateHelper.isSameDay($0.displayDate, selectedDate, in: zone) }
            let match = matchingEvening ?? days.first { day in
                day.windows.contains { AstroDateHelper.isSameDay($0.bestTime, selectedDate, in: zone) }
            }
            selectedID = match?.id
        } else {
            selectedID = nil
        }
    }
}
