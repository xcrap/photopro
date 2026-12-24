import SwiftUI

/// The next event over the Sun's path through the day.
struct HomeHero: View {
    let reference: Date
    @Environment(LocationStore.self) private var location
    @Environment(PlanningStore.self) private var plan
    @Environment(SettingsStore.self) private var settings
    @Environment(\.compactPhone) private var compact
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var timeSize: CGFloat = 46
    @State private var skies = Memo<DaySky.Key, DaySky>()

    private var zone: TimeZone { location.timeZone }

    var body: some View {
        let day = PlannerDay(containing: plan.date(in: zone), in: zone)
        let sky = skies.value(for: DaySky.Key(start: day.start, end: day.end, latitude: location.latitude, longitude: location.longitude), make: DaySky.init)
        let sun = LocalSunDay(day: day, lat: location.latitude, lon: location.longitude)
        let next = Countdown.getNextEvent(now: reference, latitude: location.latitude, longitude: location.longitude, timeZone: zone)
        let event = next.flatMap { plan.isLive || AstroDateHelper.isSameDay(reference, $0.time, in: zone) ? $0 : nil }
        VStack(alignment: .leading, spacing: compact ? Theme.spacingSM : Theme.spacingMD) {
            if let event {
                if event.type == .meteorShower {
                    reading(event, sun: sun)
                } else {
                    NavigationLink(value: ShotMap(time: event.time, body: event.type.isLunar ? .moon : .sun)) {
                        reading(event, sun: sun)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Plan this event on the map")
                    .accessibilityIdentifier("nextEventMap")
                }
            } else {
                Label("The Sun and Moon do not rise or set \(plan.isLive ? "before tomorrow ends" : "on this day")", systemImage: "horizon")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.primary)
                    .padding(.vertical, Theme.spacingSM)
            }
            SkyCurve(sky: sky, now: plan.isLive ? plan.now : nil,
                     highlight: event.map { SkyCurve.Highlight(time: $0.time, isMoon: $0.type.isLunar, accent: accent($0.type)) })
                .frame(height: compact ? 104 : 146)
            VStack(spacing: Theme.spacingXS) {
                LightBar(sky: sky)
                marks(sun, sky: sky)
            }
        }
    }

    private func accent(_ type: CountdownEventType) -> Color {
        switch type {
        case .blueHourAM, .blueHourPM, .moonrise, .moonset, .meteorShower: Theme.moonAccent
        case .goldenHourAM, .goldenHourPM, .sunrise, .sunset: Theme.sunAccent
        }
    }

    private func reading(_ event: CountdownEvent, sun: LocalSunDay) -> some View {
        let large = typeSize >= .xxLarge
        let layout = large
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.spacingXS))
            : AnyLayout(HStackLayout(alignment: .lastTextBaseline, spacing: Theme.spacingMD))
        return VStack(alignment: .leading, spacing: 0) {
            Label(event.label, systemImage: event.type.icon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(accent(event.type))
            layout {
                Text(Formatting.formatTime(event.time, format: settings.timeFormat, timeZone: zone))
                    .font(.system(size: compact ? timeSize * 0.8 : timeSize, weight: .medium, design: .rounded))
                    .tracking(-1)
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if !large { Spacer(minLength: 0) }
                VStack(alignment: large ? .leading : .trailing, spacing: 2) {
                    Text(plan.isLive ? Formatting.formatTimeUntil(event.time, from: reference, timeZone: zone) : "First event of the day")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.foreground)
                    if let end = end(of: event, sun: sun) {
                        Text("Lasts \(Formatting.formatDuration(minutes: end.timeIntervalSince(event.time) / 60))")
                            .font(.subheadline)
                            .foregroundStyle(Theme.mutedForeground)
                    }
                }
                .multilineTextAlignment(large ? .leading : .trailing)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// When a golden or blue hour is over.
    private func end(of event: CountdownEvent, sun: LocalSunDay) -> Date? {
        sun.samples.lazy.compactMap { times in
            [(times.goldenHourMorningStart, times.goldenHourMorningEnd), (times.goldenHourStart, times.goldenHourEnd),
             (times.blueHourMorningStart, times.blueHourMorningEnd), (times.blueHourEveningStart, times.blueHourEveningEnd)]
                .first { $0.0 == event.time }?.1
        }.first
    }

    /// Every sunrise and sunset of the day, under the bar.
    @ViewBuilder
    private func marks(_ sun: LocalSunDay, sky: DaySky) -> some View {
        let events = (sun.occurrences(\.sunrise).map { (time: $0, rises: true) } + sun.occurrences(\.sunset).map { (time: $0, rises: false) })
            .sorted { $0.time < $1.time }
        if !events.isEmpty {
            TimeAxis {
                ForEach(events, id: \.time) { event in
                    let time = Formatting.formatTime(event.time, format: settings.timeFormat, timeZone: zone)
                    HStack(spacing: 3) {
                        Image(systemName: event.rises ? "sunrise.fill" : "sunset.fill").foregroundStyle(Theme.sunAccent)
                        Text(time).foregroundStyle(Theme.primary)
                    }
                    .font(.caption.weight(.medium).monospacedDigit())
                    .timeShare(sky.share(event.time))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(event.rises ? "Sunrise" : "Sunset"), \(time)")
                    .accessibilityAddTraits(.isStaticText)
                }
            }
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
    }
}
