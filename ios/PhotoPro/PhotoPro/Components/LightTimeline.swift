import SwiftUI

struct LightEvent {
    let time: Date
    let title: String
    let symbol: String
    let accent: Color

    private static func morning(_ times: SunTimes) -> [LightEvent] {
        [
            times.nightEnd.map { LightEvent(time: $0, title: "Night ends", symbol: "moon.stars", accent: Theme.moonAccent) },
            times.blueHourMorningStart.map { LightEvent(time: $0, title: "Blue hour", symbol: "sun.haze", accent: Theme.moonAccent) },
            times.goldenHourMorningStart.map { LightEvent(time: $0, title: "Golden hour", symbol: "sun.horizon", accent: Theme.sunAccent) },
            times.sunrise.map { LightEvent(time: $0, title: "Sunrise", symbol: "sunrise", accent: Theme.sunAccent) }
        ].compactMap { $0 }
    }

    private static func evening(_ times: SunTimes) -> [LightEvent] {
        [
            times.goldenHourStart.map { LightEvent(time: $0, title: "Golden hour", symbol: "sun.horizon", accent: Theme.sunAccent) },
            times.sunset.map { LightEvent(time: $0, title: "Sunset", symbol: "sunset", accent: Theme.sunAccent) },
            times.blueHourEveningStart.map { LightEvent(time: $0, title: "Blue hour", symbol: "sun.haze", accent: Theme.moonAccent) },
            times.nightStart.map { LightEvent(time: $0, title: "Night begins", symbol: "moon.stars", accent: Theme.moonAccent) }
        ].compactMap { $0 }
    }

    /// Only show events on the labeled local day. A pinned date includes both
    /// sequences. Live mode advances to the next sequence after the last event.
    static func schedule(_ sun: SunTimes, on date: Date, zone: TimeZone, live: Bool,
                         tomorrow: (Date) -> SunTimes) -> [LightEvent] {
        func events(_ times: SunTimes, on day: Date) -> [LightEvent] {
            (morning(times) + evening(times))
                .filter { AstroDateHelper.isSameDay($0.time, day, in: zone) }
                .sorted { $0.time < $1.time }
        }
        let today = events(sun, on: date)
        guard live else { return today }
        let remaining = today.filter { $0.time > date }
        if !remaining.isEmpty || today.isEmpty { return Array(remaining.prefix(4)) }
        let next = AstroDateHelper.addDays(1, to: date, in: zone)
        return Array(events(tomorrow(next), on: next).prefix(4))
    }
}

struct LightTimeline: View {
    let events: [LightEvent]
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(SettingsStore.self) private var settings
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .callout) private var column: CGFloat = 58

    var body: some View {
        if let first = events.first {
            let zone = location.timeZone
            let day = plan.isLive ? Formatting.formatRelativeDay(first.time, from: plan.now, timeZone: zone)
                                  : Formatting.formatDateShort(first.time, timeZone: zone)
            ObservatoryHeading("Light timeline", aside: day)
            timeline
        }
    }

    private var timeline: some View {
        VStack(spacing: 0) {
            ForEach(events.indices, id: \.self) { index in
                let event = events[index]
                let time = Formatting.formatTime(event.time, format: settings.timeFormat, timeZone: location.timeZone)
                NavigationLink(value: ShotMap(time: event.time, body: .sun)) {
                    HStack(spacing: Theme.spacingLG) {
                        if typeSize >= .xxLarge {
                            VStack(alignment: .leading) {
                                Text(time).font(.system(.callout, design: .rounded, weight: .medium))
                                Text(event.title).foregroundStyle(Theme.primary)
                            }
                            .padding(.vertical, Theme.spacingSM)
                        } else {
                            Text(time)
                                .font(.system(.callout, design: .rounded, weight: .medium).monospacedDigit())
                                .frame(width: settings.timeFormat == .twelveHour ? column * 1.48 : column, alignment: .leading)
                            marker(index, color: event.accent)
                            Text(event.title).font(.callout).foregroundStyle(Theme.primary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: event.symbol)
                            .foregroundStyle(event.accent)
                            .frame(width: 24)
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(event.title), \(time)")
                .accessibilityHint("Show on the map")
                .accessibilityIdentifier("lightEventMap")
            }
        }
        .padding(.horizontal, Theme.spacingXS)
    }

    private func marker(_ index: Int, color: Color) -> some View {
        Circle()
            .strokeBorder(color, lineWidth: 1.5)
            .frame(width: 9, height: 9)
            .background {
                VStack(spacing: 0) {
                    Rectangle().fill(index == 0 ? .clear : Theme.hairline)
                    Color.clear.frame(height: 18)
                    Rectangle().fill(index == events.count - 1 ? .clear : Theme.hairline)
                }
                .frame(width: 1, height: 44)
            }
            .frame(width: 12)
            .accessibilityHidden(true)
    }
}
