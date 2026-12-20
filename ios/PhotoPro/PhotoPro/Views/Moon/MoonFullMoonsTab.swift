import SwiftUI

struct MoonFullMoonsTab: View {
    @Environment(PlanningStore.self) private var plan
    @Environment(LocationStore.self) private var location
    @Environment(WeatherStore.self) private var weather
    @Environment(SettingsStore.self) private var settings

    var body: some View {
        let zone = location.timeZone
        let fullMoons = FullMoonFinder.findFullMoons(startDate: plan.eventsStart(in: zone), months: 12, timeZone: zone)
        LazyVStack(alignment: .leading, spacing: Theme.spacingMD) {
            ForEach(fullMoons) { moon in
                let time = Formatting.formatTime(moon.date, format: settings.timeFormat, timeZone: zone)
                VStack(alignment: .leading, spacing: Theme.spacingSM) {
                    Text("\(Formatting.formatDate(moon.date, timeZone: zone)) at \(time)")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.moonAccent)
                    HStack(spacing: Theme.spacingMD) {
                        MoonPhaseIcon(phase: 0.5, size: 44).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: Theme.spacingXS) {
                            Text(moon.folkName).font(.headline).accessibilityAddTraits(.isHeader)
                            if moon.isSupermoon { Text("Supermoon").foregroundStyle(Theme.sunAccent) }
                            if let distance = moon.distance {
                                Text(Formatting.formatDistance(distance)).font(.subheadline).foregroundStyle(Theme.mutedForeground)
                            }
                        }
                    }
                    if let evening = AstroDateHelper.calendar(for: zone).date(bySettingHour: 22, minute: 0, second: 0, of: moon.date),
                       let score = weather.getScoreForTime(evening, profile: .clearSky) {
                        Text("Weather at \(Formatting.formatTime(evening, format: settings.timeFormat, timeZone: zone))")
                            .font(.subheadline)
                        WeatherBadge(conditions: score, showRating: true)
                    }
                    NavigationLink(value: ShotMap(time: moon.date, body: .moon)) {
                        Label("Plan on map", systemImage: "map").frame(minHeight: 44)
                    }
                }
                .surfaceCard(accent: Theme.moonAccent)
            }
        }
    }
}
