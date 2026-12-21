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
                events("Sunrise", symbol: "sunrise", at: sun.occurrences(\.sunrise),
                       missing: sun.absence(\.sunrise, name: "sunrise"), compact: true)
                events("Solar noon", symbol: "sun.max", at: sun.occurrences(\.solarNoon), compact: true)
                events("Sunset", symbol: "sunset", at: sun.occurrences(\.sunset),
                       missing: sun.absence(\.sunset, name: "sunset"), compact: true)
            }
            .observatoryPanel()

            TerrainHorizonCard(date: date)
                .padding(.top, Theme.spacingXL)

            ObservatoryHeading("Photography hours")
            let blue = windows("Blue hour", of: sun, span: times.blueHourSpan, lower: -6, upper: -4,
                               morning: (times.blueHourMorningStart, times.blueHourMorningEnd),
                               evening: (times.blueHourEveningStart, times.blueHourEveningEnd),
                               symbols: ("sun.horizon", "sun.horizon", "sun.horizon"), accent: Theme.moonAccent)
            let golden = windows("Golden hour", of: sun, span: times.goldenHourSpan, lower: -4, upper: 6,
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
                events("Night ends", symbol: "moon.stars", at: sun.occurrences(\.nightEnd),
                       missing: sun.absence(\.nightEnd, altitude: -18, name: "end of night"), accent: Theme.moonAccent)
                events("Nautical dawn", symbol: "moon.haze", at: sun.occurrences(\.nauticalDawn),
                       missing: sun.absence(\.nauticalDawn, altitude: -12, name: "nautical dawn"), accent: Theme.moonAccent)
                events("Dawn", symbol: "sun.horizon", at: sun.occurrences(\.dawn),
                       missing: sun.absence(\.dawn, altitude: -6, name: "dawn"))
                events("Dusk", symbol: "sun.horizon", at: sun.occurrences(\.dusk),
                       missing: sun.absence(\.dusk, altitude: -6, name: "dusk"))
                events("Nautical dusk", symbol: "moon.haze", at: sun.occurrences(\.nauticalDusk),
                       missing: sun.absence(\.nauticalDusk, altitude: -12, name: "nautical dusk"), accent: Theme.moonAccent)
                events("Night begins", symbol: "moon.stars", at: sun.occurrences(\.nightStart),
                       missing: sun.absence(\.nightStart, altitude: -18, name: "start of night"), accent: Theme.moonAccent)
            }
            .observatoryPanel()
        }
    }

    @ViewBuilder
    private func events(_ title: String, symbol: String, at dates: [Date], missing: String? = nil,
                        accent: Color = Theme.sunAccent, compact: Bool = false) -> some View {
        if dates.isEmpty {
            event(title, symbol: symbol, at: nil, accent: accent, note: missing, compact: compact)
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
    private func windows(_ name: String, of sun: LocalSunDay, span: LightSpan, lower: Double, upper: Double,
                         morning: (start: Date?, end: Date?), evening: (start: Date?, end: Date?),
                         symbols: (morning: String, evening: String, allDay: String),
                         accent: Color) -> (morning: HourRow, evening: HourRow?) {
        func row(_ title: String, _ symbol: String, _ window: (start: Date?, end: Date?), note: String? = nil) -> HourRow {
            let value: String, open: String?
            switch (window.start, window.end) {
            case let (start?, end?): (value, open) = ("\(time(start)) to \(time(end))", nil)
            case let (start?, nil): (value, open) = ("From \(time(start))", "Continues through the night")
            case let (nil, end?): (value, open) = ("Until \(time(end))", "Continues from the night")
            case (nil, nil): (value, open) = (time(nil), sun.outside(lower, upper))
            }
            return HourRow(title: title, symbol: symbol, value: value, note: note ?? open,
                           link: window.start ?? window.end, accent: accent)
        }
        switch span {
        case .allDay:
            return (row(name, symbols.allDay, (morning.start, evening.end),
                        note: "The Sun stays below \(LocalSunDay.label(upper)) all day"), nil)
        case .allDayAndNight:
            let range = "\(LocalSunDay.label(lower)) and \(LocalSunDay.label(upper))"
            return (HourRow(title: name, symbol: symbols.allDay, value: "All day",
                            note: "The Sun stays between \(range)", link: nil, accent: accent), nil)
        case .morningAndEvening, .throughTheNight, .none:
            return (row("Morning \(name.lowercased())", symbols.morning, morning),
                    row("Evening \(name.lowercased())", symbols.evening, evening))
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
