import SwiftUI

struct SunCurrentTab: View {
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings

    private var zone: TimeZone { location.timeZone }

    var body: some View {
        let date = plan.date(in: zone)
        let sun = LocalSunDay(day: PlannerDay(containing: date, in: zone), lat: location.latitude, lon: location.longitude)
        let times = sun.solar
        let timeline = LightEvent.schedule(sun, at: date, live: plan.isLive)

        VStack(alignment: .leading, spacing: 0) {
            dial(sun, at: date)

            LightTimeline(events: timeline)

            ObservatoryHeading("Daylight")
            VStack(spacing: 0) {
                events("Sunrise", symbol: "sunrise", at: sun.occurrences(\.sunrise), compact: true)
                events("Solar noon", symbol: "sun.max", at: sun.occurrences(\.solarNoon), compact: true)
                events("Sunset", symbol: "sunset", at: sun.occurrences(\.sunset), compact: true)
            }
            .observatoryPanel()

            TerrainHorizonCard(date: date)
                .padding(.top, Theme.spacingXL)

            ObservatoryHeading("Photography hours")
            let blue = windows("Blue hour", span: times.blueHourSpan, lower: "−6°", upper: "−4°",
                               morning: (times.blueHourMorningStart, times.blueHourMorningEnd),
                               evening: (times.blueHourEveningStart, times.blueHourEveningEnd),
                               symbols: ("sun.horizon", "sun.horizon", "sun.horizon"), accent: Theme.moonAccent)
            let golden = windows("Golden hour", span: times.goldenHourSpan, lower: "−4°", upper: "6°",
                                 morning: (times.goldenHourMorningStart, times.goldenHourMorningEnd),
                                 evening: (times.goldenHourStart, times.goldenHourEnd),
                                 symbols: ("sunrise", "sunset", "sun.min"), accent: Theme.sunAccent)
            let hours = [blue.morning, golden.morning, golden.evening, blue.evening].compactMap { $0 }
            ForEach(hours.indices, id: \.self) { index in
                if index > 0 { ObservatoryDivider() }
                let hour = hours[index]
                event(hour.title, symbol: hour.symbol, at: hour.link, window: hour.value, accent: hour.accent, note: hour.note)
            }

            ObservatoryHeading("Twilight")
            VStack(spacing: 0) {
                events("Night ends", symbol: "moon.stars", at: sun.occurrences(\.nightEnd), accent: Theme.moonAccent)
                events("Nautical dawn", symbol: "moon.haze", at: sun.occurrences(\.nauticalDawn), accent: Theme.moonAccent)
                events("Dawn", symbol: "sun.horizon", at: sun.occurrences(\.dawn))
                events("Dusk", symbol: "sun.horizon", at: sun.occurrences(\.dusk))
                events("Nautical dusk", symbol: "moon.haze", at: sun.occurrences(\.nauticalDusk), accent: Theme.moonAccent)
                events("Night begins", symbol: "moon.stars", at: sun.occurrences(\.nightStart), accent: Theme.moonAccent)
            }
            .observatoryPanel()
        }
    }

    @ViewBuilder
    private func events(_ title: String, symbol: String, at dates: [Date],
                        accent: Color = Theme.sunAccent, compact: Bool = false) -> some View {
        if dates.isEmpty {
            event(title, symbol: symbol, at: nil, accent: accent, compact: compact)
        } else {
            ForEach(dates, id: \.self) { date in
                event(title, symbol: symbol, at: date, accent: accent, compact: compact)
            }
        }
    }

    @ViewBuilder
    private func dial(_ sun: LocalSunDay, at date: Date) -> some View {
        if let message = sun.polarState.message {
            let up = sun.polarState == .alwaysUp
            ObservatoryDial(title: "Daylight", symbol: up ? "sun.max.fill" : "moon.fill",
                            value: up ? "All day" : "None", detail: message,
                            progress: up ? 1 : 0, accent: Theme.sunAccent)
        } else if plan.isLive, let change = sun.nextChange(after: date) {
            let rise = change.next.rising
            let end = change.next.time
            countdown(rise ? "Until sunrise" : "Daylight left", from: change.previous, to: end, at: date,
                      detail: "\(rise ? "Sunrise" : "Sunset") at \(time(end))")
        } else if let length = sun.daylight {
            let detail = sun.occurrences(\.sunset).last.map { "Sunset at \(time($0))" } ?? "No sunset on this day"
            ObservatoryDial(title: "Daylight", symbol: "sun.max.fill",
                            value: Formatting.formatDuration(minutes: length / 60),
                            detail: detail, progress: length / sun.day.end.timeIntervalSince(sun.day.start),
                            accent: Theme.sunAccent)
        } else {
            ObservatoryDial(title: "Daylight", symbol: "sun.horizon.fill", value: time(nil),
                            detail: "Day length unavailable", progress: 0, accent: Theme.sunAccent)
        }
    }

    private func countdown(_ title: String, from start: Date?, to end: Date, at date: Date, detail: String) -> some View {
        let progress = start.map { date.timeIntervalSince($0) / max(1, end.timeIntervalSince($0)) } ?? 0
        return ObservatoryDial(title: title, symbol: "sun.horizon.fill",
                               value: Formatting.formatCountdown(seconds: Int(end.timeIntervalSince(date))),
                               detail: detail, progress: min(1, max(0, progress)), accent: Theme.sunAccent)
    }

    private struct HourRow {
        let title: String
        let symbol: String
        let value: String
        var note: String?
        let link: Date?
        let accent: Color
    }

    /// The morning and evening rows of a golden or blue hour (ALGORITHM.md → "Photographer hours").
    /// A window that runs all day gets one row; a window open at one end shows only the boundary
    /// the Sun crosses, never another time in place of the missing one.
    private func windows(_ name: String, span: LightSpan, lower: String, upper: String,
                         morning: (start: Date?, end: Date?), evening: (start: Date?, end: Date?),
                         symbols: (morning: String, evening: String, allDay: String),
                         accent: Color) -> (morning: HourRow, evening: HourRow?) {
        let morningTitle = "Morning \(name.lowercased())"
        let eveningTitle = "Evening \(name.lowercased())"
        func range(_ start: Date?, _ end: Date?) -> String {
            guard let start, let end else { return time(nil) }
            return "\(time(start)) to \(time(end))"
        }
        switch span {
        case .allDay:
            return (HourRow(title: name, symbol: symbols.allDay, value: range(morning.start, evening.end),
                            note: "The Sun stays below \(upper) all day", link: morning.start, accent: accent), nil)
        case .allDayAndNight:
            return (HourRow(title: name, symbol: symbols.allDay, value: "All day",
                            note: "The Sun stays between \(lower) and \(upper)", link: nil, accent: accent), nil)
        case .throughTheNight:
            return (HourRow(title: morningTitle, symbol: symbols.morning, value: "Until \(time(morning.end))",
                            note: "Continues from the night", link: morning.end, accent: accent),
                    HourRow(title: eveningTitle, symbol: symbols.evening, value: "From \(time(evening.start))",
                            note: "Continues through the night", link: evening.start, accent: accent))
        case .morningAndEvening, .none:
            return (HourRow(title: morningTitle, symbol: symbols.morning, value: range(morning.start, morning.end),
                            link: morning.end == nil ? nil : morning.start, accent: accent),
                    HourRow(title: eveningTitle, symbol: symbols.evening, value: range(evening.start, evening.end),
                            link: evening.end == nil ? nil : evening.start, accent: accent))
        }
    }

    @ViewBuilder
    private func event(_ title: String, symbol: String, at date: Date?, window: String? = nil,
                       accent: Color = Theme.sunAccent, note: String? = nil, compact: Bool = false) -> some View {
        let value = window ?? time(date)
        let row = ObservatoryRow(title, value: value, symbol: symbol, accent: accent, note: note, compact: compact)
        if let date {
            NavigationLink(value: ShotMap(time: date, body: .sun)) {
                row.frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Show on the map at \(time(date))")
        } else {
            row
        }
    }

    private func time(_ date: Date?) -> String {
        // At high latitudes some solar events occur past local midnight.
        if let date, !AstroDateHelper.isSameDay(date, plan.date(in: zone), in: zone) {
            return Formatting.formatDateTime(date, format: settings.timeFormat, timeZone: zone)
        }
        return Formatting.formatTime(date, format: settings.timeFormat, timeZone: zone)
    }
}
