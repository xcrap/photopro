import SwiftUI

/// Whether this night is worth it: its score, the clouds hour by hour, the darkness, the Moon and the
/// next nights without moonlight.
struct NightTonightTab: View {
    let showMeteors: () -> Void
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings
    @Environment(WeatherStore.self) private var weather
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var nights = Memo<NightSky.Key, NightSky?>()
    @State private var calendar = Memo<NightSky.Key, [NightSky.DarkHours]>()

    private var zone: TimeZone { location.timeZone }

    var body: some View {
        let date = plan.date(in: zone)
        let evening = plan.isLive
            ? NightSky.evening(at: date, latitude: location.latitude, longitude: location.longitude, timeZone: zone)
            : AstroDateHelper.localNoon(for: date, in: zone)
        let key = NightSky.Key(evening: evening, latitude: location.latitude, longitude: location.longitude, timeZone: zone)
        let window = weather.dailyScores.first { AstroDateHelper.isSameDay($0.displayDate, evening, in: zone) }?
            .windows.first { $0.profile == .night }
        VStack(alignment: .leading, spacing: 0) {
            ForecastWarning()
            if let night = nights.value(for: key, make: NightSky.init) {
                let hours = (weather.forecast?.points ?? []).filter { night.sky.contains($0.time) }
                verdict(night, window, hasForecast: !hours.isEmpty)
                NightChart(night: night, hours: hours, best: window.map { $0.bestTime..<$0.end })
                    .padding(.top, Theme.spacingLG)
                if !hours.isEmpty { ForecastCredit() }
            } else {
                PolarNotice(message: "The Sun does not set \(plan.isLive ? "tonight" : "that night")")
            }
            ObservatoryHeading("Moonless dark sky", aside: "Hours per night")
            DarkCalendar(nights: calendar.value(for: key) { NightSky.darkHours($0, nights: 14) })
            shower
        }
    }

    private func verdict(_ night: NightSky, _ window: PhotoWindow?, hasForecast: Bool) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.spacingSM))
            : AnyLayout(HStackLayout(spacing: Theme.spacingLG))
        return layout {
            if let window { ScoreRing(score: window.score, size: 74) }
            VStack(alignment: .leading, spacing: 3) {
                Text(window.map { night.title(for: $0.conditions) } ?? (plan.isLive ? "Tonight" : Formatting.formatNight(from: night.evening, timeZone: zone)))
                    .font(.title3.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(window?.conditions.summary ?? (hasForecast ? night.unscored(at: plan.now) : missingForecast))
                    .font(.subheadline)
                    .foregroundStyle(Theme.primary)
                Text(night.darkSummary)
                    .font(.subheadline)
                    .foregroundStyle(Theme.moonAccent)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var missingForecast: String {
        if weather.forecast != nil { return "No forecast for this night" }
        return weather.error ?? "Checking conditions"
    }

    @ViewBuilder
    private var shower: some View {
        if let shower = MeteorCalculator.getNextMeteorShower(
            fromDate: plan.eventsStart(in: zone), userLatitude: location.latitude, longitude: location.longitude,
            timeZone: zone, includingRecentPeaks: true
        ) {
            ObservatoryHeading("Next meteor shower")
            Button(action: showMeteors) {
                ObservatoryRow(shower.name, value: MeteorCalculator.nightLabel(for: shower, longitude: location.longitude, timeZone: zone),
                               symbol: "sparkles", accent: Theme.moonAccent,
                               note: "Up to \(shower.zhr) an hour in a perfect sky, Moon \(Int(shower.moonIllumination.rounded()))% lit")
            }
            .buttonStyle(.plain)
            .observatoryPanel()
            .accessibilityHint("Show the peak time and viewing conditions for \(shower.name)")
            .accessibilityIdentifier("nextShower")
        }
    }
}

/// One night on one time axis: clouds, light and Moon.
private struct NightChart: View {
    let night: NightSky
    /// The forecast hours of the night, if any.
    let hours: [HourlyWeather]
    /// The hours behind the night's score.
    let best: Range<Date>?
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption2) private var labelSize: CGFloat = 11

    private static let barHeight: CGFloat = 54
    private var zone: TimeZone { location.timeZone }
    private var sky: DaySky { night.sky }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.spacingMD) {
            if !hours.isEmpty { clouds }
            VStack(alignment: .leading, spacing: 6) {
                heading("Darkness")
                LightBar(sky: sky, height: 14)
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                heading("Moon up", aside: night.moonSummary(format: settings.timeFormat, timeZone: zone))
                Canvas { context, size in
                    context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white.opacity(0.07)))
                    for interval in sky.moonUp {
                        let start = sky.share(interval.start) * size.width
                        context.fill(Path(CGRect(x: start, y: 0, width: sky.share(interval.end) * size.width - start, height: size.height)),
                                     with: .color(Theme.moonAccent))
                    }
                }
                .frame(height: 6)
                .clipShape(Capsule())
            }
            .accessibilityElement(children: .combine)
            times
        }
        .padding(.vertical, Theme.spacingMD)
        .observatoryPanel(inset: Theme.spacingLG)
    }

    private func heading(_ title: String, aside: String = "") -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).fontWeight(.semibold).foregroundStyle(Theme.primary)
            Spacer(minLength: Theme.spacingSM)
            Text(aside).foregroundStyle(Theme.mutedForeground).multilineTextAlignment(.trailing)
        }
        .font(.caption.monospacedDigit())
    }

    // MARK: - Clouds

    private func time(_ date: Date) -> String {
        Formatting.formatForecastTime(date, format: settings.timeFormat, timeZone: zone)
    }

    private var clouds: some View {
        let bestHours = best.map { "Best \(time($0.lowerBound)) to \(time($0.upperBound))" } ?? ""
        let byHour = hours.map { "\(time($0.time)) \($0.cloudCover)%" }.joined(separator: ", ")
        return VStack(alignment: .leading, spacing: 6) {
            heading("Clouds, %", aside: bestHours)
            Canvas { [labelSize, best] context, size in
                let hour = 3600 / sky.end.timeIntervalSince(sky.start) * size.width
                let width = min(max(hour - 4, 3), 26)
                let top = size.height - Self.barHeight
                func label(_ point: HourlyWeather) -> GraphicsContext.ResolvedText {
                    context.resolve(Text("\(point.cloudCover)").font(.system(size: labelSize, weight: .medium).monospacedDigit())
                        .foregroundStyle(best?.contains(point.time) == true ? Theme.foreground : Theme.mutedForeground))
                }
                // Name as many hours as there is room for, and always the first of the best ones.
                let widest = hours.map { label($0).measure(in: size).width }.max() ?? 0
                let every = max(1, Int(((widest + 4) / hour).rounded(.up)))
                let first = hours.firstIndex { $0.time == best?.lowerBound } ?? 0
                for point in hours {
                    let left = max(sky.share(point.time) * size.width - width / 2, 0)
                    let right = min(sky.share(point.time) * size.width + width / 2, size.width)
                    let color = best?.contains(point.time) == true ? Theme.moonAccent : Theme.primary.opacity(0.62)
                    let height = max(2, Self.barHeight * Double(point.cloudCover) / 100)
                    context.fill(Path(roundedRect: CGRect(x: left, y: top, width: right - left, height: Self.barHeight), cornerRadius: 4),
                                 with: .color(.white.opacity(0.05)))
                    context.fill(Path(roundedRect: CGRect(x: left, y: size.height - height, width: right - left, height: height),
                                      cornerRadius: min(4, height / 2)), with: .color(color))
                }
                // A name moved in from the edge can reach the next one, so leave out what has no room.
                var taken: [ClosedRange<CGFloat>] = []
                for index in [first] + stride(from: first % every, to: hours.count, by: every) {
                    let name = label(hours[index]), half = name.measure(in: size).width / 2
                    let x = min(max(sky.share(hours[index].time) * size.width, half), size.width - half)
                    guard !taken.contains(where: { $0.overlaps(x - half - 2...x + half + 2) }) else { continue }
                    taken.append(x - half - 2...x + half + 2)
                    context.draw(name, at: CGPoint(x: x, y: top - 3), anchor: .bottom)
                }
            }
            .frame(height: Self.barHeight + labelSize + 6)
            // Larger type names fewer hours.
            ViewThatFits(in: .horizontal) {
                ForEach([1, 2, 4], id: \.self) { hourLabels(ticks(spread: $0)) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Clouds by hour")
        .accessibilityValue(bestHours.isEmpty ? byHour : "\(bestHours). \(byHour)")
    }

    private func hourLabels(_ ticks: [Date]) -> some View {
        TimeAxis {
            ForEach(ticks, id: \.self) { tick in
                Text(Formatting.string(from: tick, pattern: settings.timeFormat == .twelveHour ? "h a" : "HH", timeZone: zone))
                    // Three 12-hour labels only just miss a small phone at the largest size.
                    .font(.system(size: min(labelSize, 38)).monospacedDigit())
                    .foregroundStyle(Theme.mutedForeground)
                    .timeShare(sky.share(tick))
            }
        }
    }

    /// Whole hours, about five of them, or fewer with a wider spread.
    private func ticks(spread: Int) -> [Date] {
        let length = sky.end.timeIntervalSince(sky.start) / 3600
        let step = (length <= 8 ? 2 : length <= 16 ? 3 : 6) * spread
        let calendar = AstroDateHelper.calendar(for: zone)
        guard let first = calendar.dateInterval(of: .hour, for: sky.start)?.end else { return [] }
        return stride(from: 0, to: Int(length) + 1, by: 1)
            .map { first.addingTimeInterval(Double($0) * 3600) }
            .filter { sky.contains($0) && calendar.component(.hour, from: $0).isMultiple(of: step) }
    }

    // MARK: - Times

    private var times: some View {
        let events = [("Sunset", night.sunset), ("Fully dark", night.darkStart), ("Dawn starts", night.darkEnd), ("Sunrise", night.sunrise)]
        let large = typeSize >= .xxLarge
        let layout = large
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.spacingSM))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.spacingXS))
        return layout {
            ForEach(events, id: \.0) { title, time in
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).foregroundStyle(Theme.mutedForeground)
                    Text(Formatting.formatTime(time, format: settings.timeFormat, timeZone: zone))
                        .fontWeight(.semibold)
                        .foregroundStyle(Theme.foreground)
                }
                .accessibilityElement(children: .combine)
                if !large, title != events.last?.0 { Spacer(minLength: 0) }
            }
        }
        .font(.caption.monospacedDigit())
    }
}

/// The dark hours without the Moon of the coming nights, so the best ones stand out.
private struct DarkCalendar: View {
    let nights: [NightSky.DarkHours]
    @Environment(LocationStore.self) private var location
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption2) private var labelSize: CGFloat = 11

    var body: some View {
        // Two weeks of columns have no room for larger type.
        let shown = typeSize.isAccessibilitySize ? Array(nights.prefix(5)) : typeSize >= .xxLarge ? Array(nights.prefix(7)) : nights
        let most = max(1, shown.map(\.hours).max() ?? 0)
        Group {
            if shown.contains(where: { isDark($0) }) {
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(shown) { night in
                        column(night, most: most)
                    }
                }
            } else {
                Text("None of the next \(shown.count) nights has fully dark hours without the Moon.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, Theme.spacingMD)
        .observatoryPanel(inset: Theme.spacingMD)
    }

    private func isDark(_ night: NightSky.DarkHours) -> Bool {
        night.hours * 3600 >= NightSky.shortestDark
    }

    private func column(_ night: NightSky.DarkHours, most: Double) -> some View {
        let dark = isDark(night)
        let hours = night.hours < 1 ? "<1" : String(format: "%.0f", night.hours)
        return VStack(spacing: 5) {
            Text(dark ? hours : " ").foregroundStyle(Theme.foreground)
            RoundedRectangle(cornerRadius: 4)
                .fill(dark ? Theme.moonAccent.opacity(0.35 + 0.65 * night.hours / most) : .white.opacity(0.08))
                .frame(height: dark ? max(4, 58 * night.hours / most) : 4)
            Text(Formatting.string(from: night.evening, pattern: "d", timeZone: location.timeZone)).foregroundStyle(Theme.mutedForeground)
        }
        .font(.system(size: labelSize, weight: .medium).monospacedDigit())
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Formatting.formatWeekdayDate(night.evening, timeZone: location.timeZone))
        .accessibilityValue(dark ? "\(Formatting.formatDuration(minutes: night.hours * 60)) without the Moon" : "None")
        .accessibilityAddTraits(.isStaticText)
    }
}
